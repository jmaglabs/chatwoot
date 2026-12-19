require 'rails_helper'

describe Whatsapp::ServiceWindow::Settings do
  it 'starts with the rules of Meta' do
    expect(described_class.new.values).to eq(described_class::DEFAULTS)
  end

  it 'never takes a value past the limits of Meta, even when it is in the database' do
    settings = described_class.new('standard_hours' => 48, 'free_entry_point_hours' => 900, 'missing_time' => 'x',
                                   'events' => { 'agent_message' => { 'opens' => true }, 'customer_message' => { 'opens' => false } })

    expect(settings.values).to eq(described_class::DEFAULTS)
    expect(settings.applies?('agent_message', 'opens')).to be(false)
    expect(settings.applies?('customer_message', 'opens')).to be(true)
  end

  it 'takes what is inside the limits, as text or as number' do
    settings = described_class.new('standard_hours' => '12', 'show_window_info' => '0',
                                   'events' => { 'inbound_call_answered' => { 'opens' => '1', 'renews' => '0' } })

    expect(settings.standard_duration).to eq(12.hours)
    expect(settings.show_window_info?).to be(false)
    expect(settings.applies?('inbound_call_answered', 'opens')).to be(true)
    expect(settings.applies?('inbound_call_answered', 'renews')).to be(false)
  end

  it 'has an official page for every event' do
    Whatsapp::ServiceWindow::Policy::EVENTS.each_key do |type|
      expect(Whatsapp::ServiceWindow::Policy.source_url(type)).to start_with('https://developers.facebook.com/')
    end
  end
end
