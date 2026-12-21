require 'rails_helper'

RSpec.describe Macros::SilenceStep do
  def step(*params)
    { 'action_name' => 'wait_for_silence', 'action_params' => params }
  end

  it 'reads minutes, hours and days' do
    expect(described_class.duration(step('30', 'minutes'))).to eq(30.minutes)
    expect(described_class.duration(step(2, 'hours'))).to eq(2.hours)
    expect(described_class.duration(step('90', 'days'))).to eq(90.days)
  end

  it 'refuses a time that is empty, zero, negative, too long or of an unknown unit' do
    [[], ['', 'hours'], %w[0 minutes], %w[-1 hours], %w[1.5 hours], %w[91 days], %w[2 weeks], ['2']].each do |params|
      expect(described_class.duration(step(*params))).to be_nil
    end
  end

  it 'writes the time in the current language' do
    I18n.with_locale(:pt_BR) do
      expect(described_class.label(step('1', 'days'))).to eq('1 dia')
      expect(described_class.label(step('2', 'hours'))).to eq('2 horas')
    end
  end
end
