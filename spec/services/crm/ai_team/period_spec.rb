require 'rails_helper'

RSpec.describe Crm::AiTeam::Period do
  let(:account) { create(:account) }
  # Monday 2026-12-21 10:00 in Sao Paulo.
  let(:now) { Time.find_zone('America/Sao_Paulo').local(2026, 12, 21, 10) }

  def parse(text)
    described_class.parse(text, account, now: now)
  end

  it 'reads the period from pt-BR and English words' do
    expect(parse('Quantas conversas hoje?').key).to eq('today')
    expect(parse('e ontem?').key).to eq('yesterday')
    expect(parse('resumo desta semana').key).to eq('this_week')
    expect(parse('nesta semana').key).to eq('this_week')
    expect(parse('leads da última semana').key).to eq('last_7_days')
  end

  it 'reads the months and the default' do
    expect(parse('vendas do mês passado').key).to eq('last_month')
    expect(parse('como foi este mês?').key).to eq('this_month')
    expect(parse('últimos 3 meses').key).to eq('last_90_days')
    expect(parse('how many last month').key).to eq('last_month')
    expect(parse('como estamos?').key).to eq('last_30_days')
  end

  it 'builds the ranges in the account time zone' do
    today = parse('hoje')
    expect(today.range.begin).to eq(now.beginning_of_day)
    expect(today.range.begin.utc_offset).to eq(-3.hours)

    last_month = parse('mês passado')
    expect(last_month.range.begin.to_date).to eq(Date.new(2026, 11, 1))
    expect(last_month.range.end.to_date).to eq(Date.new(2026, 12, 1))
    expect(last_month.range.exclude_end?).to be(true)
  end

  it 'gives the previous period of the same length and a label' do
    period = parse('ontem')
    expect(period.previous_range.end).to eq(period.range.begin)
    expect(period.previous_range.begin).to eq(period.range.begin - 1.day)
    expect(period.label).to eq(I18n.t('crm_ai_team.periods.yesterday'))
  end
end
