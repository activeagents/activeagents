# frozen_string_literal: true

require "ipaddr"
require "net/http"

# Operator-only smoke check before opening checkouts. No repository, user
# credentials or customer commands. The fixture serves one random value.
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

      run_in_container!(name, [ "sh", "-ec", SERVE, "probe", token ], user: SANDBOX_UID)
      check_bridge!(ip, token)
    ensure
      raise ContainerError, "Could not clean up #{name}" unless terminate(name)
    end
  end

  private

  SERVE = <<~'SH'
    dir=$(mktemp -d)
    printf '%s' "$1" > "$dir/up"
    nohup timeout 60 python3 -m http.server 8080 --directory "$dir" </dev/null >/dev/null 2>&1 &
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
