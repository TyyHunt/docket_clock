module Dockets
  class DeadlinePolicy
    Link = Data.define(:claim_id, :source, :starts_at, :closes_at, :precision, :withdrawn, :gone, :duplicate_posting)
    Result = Data.define(:status, :rule, :plan_claim_id, :plan_closes_at, :plan_precision, :set_asides)

    def self.call(links, now:)
      set_asides = links.to_h { |link| [ link.claim_id, set_aside_reason(link) ] }.compact
      usable = links.reject { |link| set_asides.key?(link.claim_id) }
      return result("no_date", "D1", nil, set_asides) if usable.empty?

      future = usable.select { |link| link.closes_at > now }
      return result("closed", "D2", latest(usable), set_asides) if future.empty?

      plan = future.min_by { |link| [ link.closes_at, *preference(link) ] }
      status, rule =
        if future.map(&:source).uniq.one?
          [ "single_source", "D4" ]
        elsif future.map(&:closes_at).uniq.one?
          [ "agreed", "D5" ]
        elsif future.map { |link| link.closes_at.in_time_zone("America/New_York").to_date }.uniq.one?
          [ "hour_differs", "D6" ]
        else
          [ "conflict", "D7" ]
        end
      result(status, rule, plan, set_asides)
    end

    def self.set_aside_reason(link)
      return "gone" if link.gone
      return "withdrawn" if link.withdrawn
      return "duplicate_posting" if link.duplicate_posting
      return "no_end_date" if link.closes_at.nil?

      "ends_before_start" if link.starts_at && link.closes_at < link.starts_at
    end

    def self.latest(links)
      last = links.map(&:closes_at).max
      links.select { |link| link.closes_at == last }.min_by { |link| preference(link) }
    end

    def self.preference(link)
      [ link.source == "federal_register" ? 0 : 1, link.claim_id ]
    end

    def self.result(status, rule, plan, set_asides)
      Result.new(
        status: status,
        rule: rule,
        plan_claim_id: plan&.claim_id,
        plan_closes_at: plan&.closes_at,
        plan_precision: plan&.precision,
        set_asides: set_asides
      )
    end

    private_class_method :set_aside_reason, :latest, :preference, :result
  end
end
