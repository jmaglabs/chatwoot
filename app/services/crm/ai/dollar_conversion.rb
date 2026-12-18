# Turns the AI costs and limits saved in reais into US dollars, with the rate that made them
# (they were priced in dollars and multiplied by 6). The currency is marked on each row, so a
# row is never converted twice.
#
# Called by the migration and, every hour, by Crm::Ai::DollarConversionJob: while the images
# are being replaced (and after a rollback) the previous one still saves rows in reais, which
# come marked as BRL by the column default. A call or turn still running is left for the next
# time, because the process that started it will save its cost again.
class Crm::Ai::DollarConversion
  RATE = 6
  # A provider call ends long before this: past it, the worker died.
  RUNNING_FOR = 1.hour

  class << self
    def perform
      started_before = RUNNING_FOR.ago
      convert_usages(CrmAiUsage.where("status <> 'pending' OR created_at < ?", started_before), to_usd)
      convert_runs(CrmAiRun.where("outcome <> 'running' OR created_at < ?", started_before), to_usd)
      convert_settings(to_usd)
    end

    # Rollback of the migration.
    def revert
      convert_usages(CrmAiUsage.all, to_brl)
      convert_runs(CrmAiRun.all, to_brl)
      convert_settings(to_brl)
    end

    private

    def to_usd
      { from: 'BRL', to: 'USD', factor: "/ #{RATE}.0" }
    end

    def to_brl
      { from: 'USD', to: 'BRL', factor: "* #{RATE}.0" }
    end

    # rubocop:disable Rails/SkipsModelValidations
    def convert_usages(usages, direction)
      usages.where(cost_currency: direction[:from]).update_all(
        ["cost_cents = ROUND(cost_cents #{direction[:factor]}, 6), cost_currency = ?", direction[:to]]
      )
    end

    # The model steps of a run carry the cost of their call too.
    def convert_runs(runs, direction)
      steps = <<~SQL.squish
        (SELECT COALESCE(jsonb_agg(
           CASE WHEN jsonb_typeof(item.step -> 'cost_cents') = 'number'
             THEN jsonb_set(item.step, '{cost_cents}', to_jsonb(ROUND((item.step ->> 'cost_cents')::numeric #{direction[:factor]}, 6)))
             ELSE item.step END ORDER BY item.position), '[]'::jsonb)
         FROM jsonb_array_elements(crm_ai_runs.steps) WITH ORDINALITY AS item(step, position))
      SQL
      runs.where(cost_currency: direction[:from]).update_all(
        ["cost_cents = ROUND(cost_cents #{direction[:factor]}, 6), steps = #{steps}, cost_currency = ?", direction[:to]]
      )
    end

    # Whole cents, at least one: a limit of zero is not valid.
    def convert_settings(direction)
      limit = "LEAST(GREATEST(ROUND(monthly_budget_cents #{direction[:factor]}), 1), #{CrmAiSetting::MAX_BUDGET_CENTS})"
      CrmAiSetting.where(budget_currency: direction[:from]).update_all(
        ["monthly_budget_cents = CASE WHEN monthly_budget_cents IS NOT NULL THEN #{limit} END, budget_currency = ?", direction[:to]]
      )
    end
    # rubocop:enable Rails/SkipsModelValidations
  end
end
