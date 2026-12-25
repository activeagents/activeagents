# frozen_string_literal: true

namespace :incus do
  desc "Check Incus authentication, project and profile without creating a container"
  task preflight: :environment do
    puts JSON.pretty_generate(IncusSandboxService.new.preflight)
  rescue IncusSandboxService::ConnectionError, Faraday::Error, SystemCallError, OpenSSL::OpenSSLError => e
    abort "Incus preflight failed: #{e.message}"
  end

  %i[verify_image verify_runtime].each do |check|
    desc "Boot and destroy a fixture container, checking mTLS, image and bridge (verify_runtime also requires checkout execution)"
    task check => :environment do
      IncusRuntimeProbe.new.verify!(require_enabled: check == :verify_runtime)
      puts "Incus #{check} passed. Fixture removed."
    end
  end
end
