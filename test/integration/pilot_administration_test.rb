require "test_helper"
require_relative "../support/pilot_helpers"

class PilotAdministrationTest < ActionDispatch::IntegrationTest
  include PilotHelpers
  include ActiveJob::TestHelper

  setup do
    create_pilot_plans
    @admin = create_user(admin: true)
  end

  test "admin prepares a normalized draft without sending and sees accurate pilot reporting" do
    sign_in_as(@admin)
    assert_no_enqueued_jobs only: WorkspaceInvitationDeliveryJob do
      post "/admin/pilot_invitations", params: { invitation: { email_address: " CLIENT@EXAMPLE.COM ", workspace_name: "Client", reason: "Retainer", review_on: Date.current + 30 } }
      assert_redirected_to "/admin/pilots"
    end
    invitation = WorkspaceInvitation.last
    assert_equal "client@example.com", invitation.email_address
    assert_equal "draft", invitation.status
    assert_enqueued_with(job: WorkspaceInvitationDeliveryJob) do
      post "/admin/pilot_invitations/#{invitation.id}/deliver"
    end
    account = create_account(owner: create_user)
    ProAccess.grant!(account: account, actor: @admin, source: "retainer_pilot", reason: "Retainer", review_on: Date.current + 30)
    get "/admin/pilots"
    assert_response :success
    assert_includes response.body, "Complimentary pilot"
    assert_includes response.body, "Paying subscriber: <strong>No</strong>"
    assert_includes response.body, "Not yet"
    assert_match(/Runs this period: 0 of 10000 · Traces this period: 0 of 25000/, response.body)
    assert_match(/Pilot run allowance:\s+plan default/, response.body)
  end

  test "admin sets a run allowance and the page shows what each workspace is allowed" do
    sign_in_as(@admin)
    raised, keyless, keyed, free = %w[Raised Keyless Keyed Free].map { |name| create_account(owner: create_user, name: "#{name} workspace") }
    grant = { source: "retainer_pilot", reason: "Retainer", review_on: Date.current + 30 }
    post "/admin/pro_access_grants", params: { account_id: raised.id, grant: grant.merge(agent_runs_limit: "50000") }
    assert_redirected_to "/admin/pilots"
    assert_equal 50_000, raised.reload.effective_agent_runs_limit
    [ keyless, keyed ].each do |account|
      post "/admin/pro_access_grants", params: { account_id: account.id, grant: grant.merge(agent_runs_limit: "-1") }
    end
    keyed.provider_keys.create!(provider: "openai", credential: "sk-test-abc123")
    # Two traces in the usage period and one before it, which is not counted.
    [ Time.current, Time.current, keyed.created_at - 1.day ].each do |timestamp|
      TelemetryTrace.create!(account: keyed, trace_id: SecureRandom.hex(16), agent_class: "PilotAgent", status: "OK", timestamp: timestamp)
    end

    get "/admin/pilots"
    assert_response :success
    rows = response.body.split("<details>").drop(1).index_by { |row| row[/<summary>(\w+) workspace/, 1] }
    assert_match(/Runs this period: 0 of 50000 /, rows["Raised"])
    assert_match(/Pilot run allowance:\s+50000 a month/, rows["Raised"])
    assert_match(/Runs this period: 0 of 10000 /, rows["Keyless"])
    assert_match(/Pilot run allowance:\s+unlimited, not applied: this workspace has no provider key of its own/, rows["Keyless"])
    assert_match(/Runs this period: 0 of unlimited · Traces this period: 2 of 25000/, rows["Keyed"])
    assert_match(/Pilot run allowance:\s+unlimited\s*<br>/, rows["Keyed"])
    assert_match(/Runs this period: 0 of 25 · Traces this period: 0 of 250/, rows["Free"])
    assert_no_match(/Pilot run allowance:/, rows["Free"])
    assert_includes response.body, "Run allowance: 50000"

    assert_no_difference "ProAccessEvent.count" do
      post "/admin/pro_access_grants", params: { account_id: free.id, grant: grant.merge(agent_runs_limit: "0") }
    end
    assert_redirected_to "/admin/pilots"
    assert_nil free.reload.pro_access_grant
  end

  test "a workspace owner cannot give their own grant an allowance" do
    owner = create_user
    account = create_account(owner: owner)
    grant = ProAccess.grant!(account: account, actor: @admin, source: "retainer_pilot", reason: "Retainer", review_on: Date.current + 30)
    sign_in_as(owner)
    post "/admin/pro_access_grants", params: { account_id: account.id,
      grant: { source: "retainer_pilot", reason: "Retainer", review_on: Date.current + 30, agent_runs_limit: "-1" } }
    assert_redirected_to "/"
    assert_nil grant.reload.agent_runs_limit
    assert_equal 10_000, account.reload.effective_agent_runs_limit
  end

  test "nonadmins cannot view prepare send revoke or grant" do
    invitation = prepare_invitation(admin: @admin)
    user = create_user
    account = create_account(owner: user)
    sign_in_as(user)
    get "/admin/pilots"
    assert_redirected_to "/"
    assert_no_difference [ "WorkspaceInvitation.count", "ProAccessGrant.count" ] do
      post "/admin/pilot_invitations", params: { invitation: { email_address: "x@example.com" } }
      assert_redirected_to "/"
      post "/admin/pilot_invitations/#{invitation.id}/deliver"
      assert_redirected_to "/"
      post "/admin/pilot_invitations/#{invitation.id}/revoke"
      assert_redirected_to "/"
      post "/admin/pro_access_grants", params: { account_id: account.id, grant: { source: "retainer_pilot" } }
      assert_redirected_to "/"
    end
    assert_equal "draft", invitation.reload.status
  end

  test "delivery retries are versioned failures are visible and resending invalidates the old link" do
    invitation = prepare_invitation(admin: @admin)
    first_token = deliver_invitation(invitation)
    first_version = invitation.reload.delivery_version
    assert_no_difference "ActionMailer::Base.deliveries.size" do
      WorkspaceInvitationDeliveryJob.perform_now(invitation.id, first_version)
    end
    invitation.queue_delivery!(actor: @admin)
    assert_nil WorkspaceInvitation.for_token(first_token)
    with_method(PilotMailer, :invitation, ->(*) { raise IOError, "Synthetic delivery failure" }) do
      WorkspaceInvitationDeliveryJob.perform_now(invitation.id, invitation.reload.delivery_version)
    end
    assert_equal "delivery_failed", invitation.reload.status
    assert_equal "IOError", invitation.delivery_error
    assert_nil invitation.token_digest
    assert_no_difference "ActionMailer::Base.deliveries.size" do
      WorkspaceInvitationDeliveryJob.perform_now(invitation.id, first_version)
    end
    assert_difference "ActionMailer::Base.deliveries.size", 1 do
      token = deliver_invitation(invitation)
      assert WorkspaceInvitation.for_token(token).usable?
    end
  end

  test "email bodies containing invitation tokens are redacted from mail instrumentation" do
    invitation = prepare_invitation(admin: @admin)
    payloads = []
    subscriber = ->(*arguments) { payloads << arguments.last }
    ActiveSupport::Notifications.subscribed(subscriber, "deliver.action_mailer") do
      token = deliver_invitation(invitation)
      assert_not_includes payloads.last[:mail], token
      assert_includes ActionMailer::Base.deliveries.last.text_part.body.decoded, token
    end
  end
end
