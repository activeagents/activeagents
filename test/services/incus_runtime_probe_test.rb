# frozen_string_literal: true

require "test_helper"

class IncusRuntimeProbeTest < ActiveSupport::TestCase
  class Probe < IncusRuntimeProbe
    attr_accessor :address, :version, :enabled, :cleanup
    attr_reader :requests, :removed, :command, :checkout, :booted

    def initialize
      @requests = []
      @version = BOOT_SPEC_VERSION.to_s
      @enabled = false
      @cleanup = true
      @address = "10.100.0.27"
    end

    def preflight
      { connected: true, project: "agent-sandboxes", code_sessions_supported: true, app_runtime_supported: enabled,
        app_runtime_image: { present: true, boot_spec_version: version } }
    end

    def terminate(name)
      @removed = name
      cleanup
    end

    private

    def api_request(method, path, body)
      @requests << [ method, path, body ]
      {}
    end

    def wait_for_container_ready(*, **)
      address
    end

    def run_in_container!(_name, command, user:)
      @command = [ user, command ]
    end

    def prepare_boot(name, session, checkout, config)
      @checkout = [ name, session.session_id, checkout, config ]
      :fixture_boot
    end

    def run_boot(name, ip, boot, secrets)
      @booted = [ name, ip, boot, secrets ]
    end

    def sleep(_seconds)
    end
  end

  setup { @probe = Probe.new }

  test "a compatible image can be checked before allowing user checkouts" do
    stub_request(:get, "http://10.100.0.27:8080/up").to_return { { status: 200, body: @probe.command.last.last } }
    assert @probe.verify!
    config = @probe.requests.first.last
    assert_equal "sandbox-app-runtime", config[:source][:alias]
    assert_equal config[:name], @probe.removed
    assert_equal IncusSandboxService::SANDBOX_UID, @probe.command.first
    assert_equal [ config[:name], @probe.command.last.last, IncusRuntimeProbe::CHECKOUT, nil ], @probe.checkout
    assert_equal "file:///tmp/probe", @probe.checkout[2][:clone_url]
    assert_equal [ config[:name], @probe.address, :fixture_boot, [] ], @probe.booted
    assert config[:config]["user.expires_at"]
    assert_empty config[:config].keys.grep(/environment/)
  end

  test "strict checks reject disabled execution and a stale image before provisioning" do
    assert_raises(IncusSandboxService::ConnectionError) { @probe.verify!(require_enabled: true) }
    @probe.version = "old"
    assert_raises(IncusSandboxService::ConnectionError) { @probe.verify! }
    assert_empty @probe.requests
  end

  test "a generic success page fails the nonce check and still removes the container" do
    stub_request(:get, "http://10.100.0.27:8080/up").to_return(status: 200, body: "OK")
    @probe.enabled = true
    assert_raises(IncusSandboxService::ConnectionError) { @probe.verify!(require_enabled: true) }
    assert_equal @probe.requests.first.last[:name], @probe.removed
  end

  test "refuses to probe an address outside the bridge" do
    @probe.address = "10.8.0.7"
    assert_raises(IncusSandboxService::ConnectionError) { @probe.verify! }
    assert_nil @probe.command
    assert @probe.removed
  end

  test "fails when cleanup fails" do
    @probe.cleanup = false
    stub_request(:get, "http://10.100.0.27:8080/up").to_return { { status: 200, body: @probe.command.last.last } }
    assert_raises(IncusSandboxService::ContainerError) { @probe.verify! }
  end
end
