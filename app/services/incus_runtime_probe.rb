# frozen_string_literal: true

require "ipaddr"
require "net/http"

# Operator-only smoke check before opening checkouts. The Git
# fixture lives entirely in the disposable container and uses no credentials.
class IncusRuntimeProbe < IncusSandboxService
  def verify!(require_enabled: false)
    report = preflight
    image = report.fetch(:app_runtime_image)
    unless report[:connected] && report[:project] == "agent-sandboxes" && report[:code_sessions_supported] &&
        image[:present] && image[:boot_spec_version].to_s == BOOT_SPEC_VERSION.to_s
      raise ConnectionError, "Check the Incus project, code runner and checkout image version"
    end
    raise ConnectionError, "Checkout execution disabled" if require_enabled && !report[:app_runtime_supported]

    token = SecureRandom.hex(16)
    name = generate_container_name("probe-#{token}")
    config = build_container_config(name: name, session_id: token, owner_id: nil, sandbox_type: "app_runtime",
      timeout: 600, expires_at: 10.minutes.from_now, instance_tier: default_tier_for_sandbox_type("app_runtime"))
    created = api_request(:post, "/1.0/instances", config)
    begin
      wait_for_operation(created["operation"]) if created["operation"]
      started = api_request(:put, "/1.0/instances/#{name}/state", { action: "start", timeout: 30 })
      wait_for_operation(started["operation"]) if started["operation"]
      ip = wait_for_container_ready(name, require_service: false)
      raise ConnectionError, "Unexpected bridge address" unless IPAddr.new("10.100.0.0/24").include?(IPAddr.new(ip))

      run_in_container!(name, [ "sh", "-ec", FIXTURE, "probe", token ], user: SANDBOX_UID)
      boot = prepare_boot(name, FixtureSession.new(token), CHECKOUT, nil)
      run_boot(name, ip, boot, [])
      check_bridge!(ip, token)
    ensure
      raise ContainerError, "Could not clean up #{name}" unless terminate(name)
    end
  end

  private

  FixtureSession = Struct.new(:session_id)
  CHECKOUT = {
    repository: "local/probe", clone_url: "file:///tmp/probe", ref: "main", username: "", token: ""
  }.freeze

  # Exercise the actual Git fetch, boot spec, manifest and port forwarder.
  # Only the generated file is served. No external repository or API call.
  FIXTURE = <<~'SH'
    export HOME=/home/sandbox
    git init --quiet -b main /tmp/probe
    cd /tmp/probe
    mkdir .activeagents public
    printf '%s' "$1" > public/up
    echo '{"mcp_path":"/up","models":[]}' > manifest.json
    cat > .activeagents/sandbox.yml <<'YAML'
    setup:
      - git diff --exit-code
      - ruby --version
    manifest: cp manifest.json "$ACTION_AGENT_SANDBOX_MANIFEST"
    start: python3 -m http.server "$PORT" --bind 127.0.0.1 --directory public
    YAML
    git add .
    git -c user.name=Probe -c user.email=probe@example.invalid commit -qm fixture
  SH

  def check_bridge!(ip, token)
    http = Net::HTTP.new(ip, 8080, nil)
    http.open_timeout = http.read_timeout = 2
    http.max_retries = 0
    5.times do
      begin
        response = http.get("/up")
        return true if response.code == "200" && response.body == token
      rescue SystemCallError, Timeout::Error, EOFError
        # The process and bridge may still be starting.
      end
      sleep 1
    end
    raise ConnectionError, "Checkout container did not answer on port 8080"
  end
end
