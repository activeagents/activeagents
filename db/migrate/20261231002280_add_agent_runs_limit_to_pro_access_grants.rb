# frozen_string_literal: true

# An optional monthly agent-run allowance on a workspace's Pro grant. NULL,
# the default and the value every existing grant gets, keeps the plan's cap;
# -1 is unlimited; any other value is a higher cap. A nullable column with no
# default is a metadata-only change, so nothing is rewritten or locked.
class AddAgentRunsLimitToProAccessGrants < ActiveRecord::Migration[8.2]
  def change
    add_column :pro_access_grants, :agent_runs_limit, :integer
  end
end
