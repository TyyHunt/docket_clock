class AddClampAppliedAndPlanChecks < ActiveRecord::Migration[8.1]
  def change
    add_check_constraint :claims, "provider_modified_at <= fetched_at", name: "claims_modified_by_fetch"
    add_check_constraint :fetches, "applied_at IS NULL OR status = 'ok'", name: "fetches_applied_when_ok"
    add_check_constraint :dockets, "(plan_claim_id IS NULL) = (plan_closes_at IS NULL)", name: "dockets_plan_claim_with_instant"
  end
end
