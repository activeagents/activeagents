module Admin
  class PilotsController < BaseController
    layout "pilot"
    before_action :require_verified_user!

    def index
      @invitations = WorkspaceInvitation.pilot.includes(:account, :invited_by).order(created_at: :desc).limit(100)
      @accounts = Account.includes(:owner, :pro_access_grant, :provider_keys).order(id: :desc).limit(100)
      # One grouped count for the page; a count per workspace would be a query a row.
      @trace_counts = traces_this_period(@accounts)
      @events = ProAccessEvent.includes(:actor, pro_access_grant: :account).order(id: :desc).limit(50)
    end

    private

    # Each workspace's traces since its usage period began, as Account#telemetry_traces_this_period counts them.
    def traces_this_period(accounts)
      traces = TelemetryTrace.arel_table
      workspaces = Account.arel_table
      period_start = Arel::Nodes::NamedFunction.new("COALESCE", [ workspaces[:usage_period_start], workspaces[:created_at] ])
      TelemetryTrace.joins(:account).where(account_id: accounts.map(&:id))
        .where(traces[:timestamp].gteq(period_start)).group(traces[:account_id]).count
    end
  end
end
