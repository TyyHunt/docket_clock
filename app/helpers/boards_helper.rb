module BoardsHelper
  STATUS_LABELS = {
    "conflict" => [ "Conflict", "⚠" ],
    "hour_differs" => [ "Hour differs", "◐" ],
    "agreed" => [ "Agreed", "✓" ],
    "single_source" => [ "One source", "●" ],
    "no_date" => [ "No date", "○" ],
    "closed" => [ "Closed", "■" ],
    "retired" => [ "Retired", "→" ]
  }.freeze

  SOURCE_NAMES = { "federal_register" => "Federal Register", "regulations_gov" => "Regulations.gov" }.freeze

  def source_name(source)
    SOURCE_NAMES.fetch(source)
  end

  def status_label(status)
    STATUS_LABELS.fetch(status).first
  end

  def status_with_icon(status)
    label, icon = STATUS_LABELS.fetch(status)
    safe_join([ tag.span(icon, aria: { hidden: true }), " ", label ])
  end

  def federal_register_value(docket, claim)
    return eastern(claim.closes_at, claim.closes_precision) if claim

    numbers = docket.awaiting_numbers
    numbers.any? ? "Awaiting Federal Register #{numbers.to_sentence}" : "None"
  end

  def eastern(time, precision)
    return "None" unless time

    local = time.in_time_zone("America/New_York")
    day = local.strftime("%b %-d, %Y")
    return "#{day}, end of day" if precision == "day"

    "#{day}, #{local.strftime(local.sec.zero? ? "%-l:%M" : "%-l:%M:%S")} #{local.hour < 12 ? "a.m." : "p.m."}"
  end
end
