module DocketsHelper
  RULES = {
    "D1" => "D1: no claim gives a usable closing time.",
    "D2" => "D2: every closing time has passed, so the plan is the latest.",
    "D4" => "D4: only one website gives a closing time still ahead.",
    "D5" => "D5: both websites give the same instant.",
    "D6" => "D6: both websites give the same day at different hours, so the earlier hour wins.",
    "D7" => "D7: the websites give different days, so the earliest still ahead wins."
  }.freeze

  SET_ASIDES = {
    "gone" => "S1: gone from a complete sweep",
    "withdrawn" => "S2: withdrawn",
    "duplicate_posting" => "S3: a duplicate posting",
    "no_end_date" => "S4: no end date given",
    "ends_before_start" => "S5: ends before it starts"
  }.freeze

  LINK_METHODS = { "rg_docket" => "Regulations.gov docket", "fr_doc_num" => "Federal Register number" }.freeze

  def rule_sentence(rule)
    RULES.fetch(rule)
  end

  def set_aside_label(reason)
    reason ? SET_ASIDES.fetch(reason) : "Used"
  end

  def link_method_label(link_method)
    LINK_METHODS.fetch(link_method)
  end

  def event_kind(event)
    event.kind.delete_prefix("docket.").tr("_", " ")
  end

  def event_state(event)
    docket = event.payload.fetch("docket")
    plan = docket["plan_closes_at"] && Time.iso8601(docket["plan_closes_at"])
    "#{status_label(docket["status"])}, plan #{eastern(plan, docket["plan_precision"])}"
  end

  def event_summary(event)
    "#{eastern(event.occurred_at, "instant")}: #{event_kind(event)}, #{event_state(event)}"
  end
end
