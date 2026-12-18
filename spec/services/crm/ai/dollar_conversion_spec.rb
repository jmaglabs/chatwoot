require 'rails_helper'

RSpec.describe Crm::Ai::DollarConversion do
  # rubocop:disable Rails/SkipsModelValidations

  # Rows as the previous image saves them: it does not know the currency column.
  def in_reais(record, column = :cost_currency)
    record.tap { record.class.where(id: record.id).update_all("#{column} = DEFAULT") }
  end
  # rubocop:enable Rails/SkipsModelValidations

  def old_usage(cents, **attributes)
    in_reais(create(:crm_ai_usage, cost_cents: cents, **attributes))
  end

  it 'saves the new rows in dollars and leaves them alone' do
    usage = create(:crm_ai_usage, cost_cents: 1.5)
    run = create(:crm_ai_run, cost_cents: 1.5)
    setting = create(:crm_ai_setting, monthly_budget_cents: 2_500)

    described_class.perform

    expect(usage.reload).to have_attributes(cost_cents: 1.5, cost_currency: 'USD')
    expect(run.reload).to have_attributes(cost_cents: 1.5, cost_currency: 'USD')
    expect(setting.reload).to have_attributes(monthly_budget_cents: 2_500, budget_currency: 'USD')
  end

  it 'turns the cost of a call into dollars once' do
    usage = old_usage(BigDecimal('5.3232'))
    expect(usage.reload.cost_currency).to eq('BRL')

    2.times { described_class.perform }

    expect(usage.reload).to have_attributes(cost_cents: BigDecimal('0.8872'), cost_currency: 'USD')
  end

  it 'turns the total of a run and the cost of each step into dollars, in the same order' do
    steps = [{ type: 'context', messages: 2 }, { type: 'model', model: 'gpt-6-luna', cost_cents: 0.162 },
             { type: 'model', cost_cents: 0.6, latency_ms: 90 }, { type: 'reply', agent: 'Luna' }]
    run = in_reais(create(:crm_ai_run, cost_cents: 0.762, steps: steps))
    empty = in_reais(create(:crm_ai_run))

    2.times { described_class.perform }

    expect(run.reload).to have_attributes(cost_cents: BigDecimal('0.127'), cost_currency: 'USD')
    expect(run.steps).to eq([{ 'type' => 'context', 'messages' => 2 },
                             { 'type' => 'model', 'model' => 'gpt-6-luna', 'cost_cents' => 0.027 },
                             { 'type' => 'model', 'cost_cents' => 0.1, 'latency_ms' => 90 },
                             { 'type' => 'reply', 'agent' => 'Luna' }])
    expect(empty.reload).to have_attributes(cost_cents: 0, steps: [], cost_currency: 'USD')
  end

  it 'turns the monthly limit into dollars once, never into zero, and keeps no limit as it is' do
    settings = [15_000, 10_000, 2, nil].map { |cents| in_reais(create(:crm_ai_setting, monthly_budget_cents: cents), :budget_currency) }

    2.times { described_class.perform }

    expect(settings.map { |setting| setting.reload.monthly_budget_cents }).to eq([2_500, 1_667, 1, nil])
    expect(settings.map(&:budget_currency).uniq).to eq(['USD'])
  end

  it 'waits for the calls and turns that the previous image is still running' do
    pending = old_usage(6, status: 'pending')
    running = in_reais(create(:crm_ai_run, outcome: 'running', cost_cents: 6))
    dead = old_usage(6, status: 'pending', created_at: 2.hours.ago)

    described_class.perform

    expect(pending.reload).to have_attributes(cost_cents: 6, cost_currency: 'BRL')
    expect(running.reload).to have_attributes(cost_cents: 6, cost_currency: 'BRL')
    expect(dead.reload).to have_attributes(cost_cents: 1, cost_currency: 'USD')

    # The previous image ends the call and saves its cost, still in reais.
    pending.update!(status: 'ok', cost_cents: 12)
    Crm::Ai::DollarConversionJob.perform_now

    expect(pending.reload).to have_attributes(cost_cents: 2, cost_currency: 'USD')
  end

  it 'goes back to reais in a rollback of the migration' do
    usage = old_usage(BigDecimal('5.3232'))
    run = in_reais(create(:crm_ai_run, cost_cents: 0.6, steps: [{ type: 'model', cost_cents: 0.6 }]))
    setting = in_reais(create(:crm_ai_setting, monthly_budget_cents: 15_000), :budget_currency)
    described_class.perform

    2.times { described_class.revert }

    expect(usage.reload).to have_attributes(cost_cents: BigDecimal('5.3232'), cost_currency: 'BRL')
    expect(run.reload).to have_attributes(cost_cents: BigDecimal('0.6'), steps: [{ 'type' => 'model', 'cost_cents' => 0.6 }])
    expect(setting.reload).to have_attributes(monthly_budget_cents: 15_000, budget_currency: 'BRL')
  end
end
