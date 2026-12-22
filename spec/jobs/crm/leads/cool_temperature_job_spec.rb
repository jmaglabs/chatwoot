require 'rails_helper'

RSpec.describe Crm::Leads::CoolTemperatureJob do
  it 'runs on the scheduled queue every hour' do
    expect(described_class.new.queue_name).to eq('scheduled_jobs')
    schedule = YAML.load_file(Rails.root.join('config/schedule.yml'))
    expect(schedule['crm_leads_cool_temperature_job']).to include('class' => described_class.name, 'cron' => '41 * * * *')
  end

  it 'cools the leads with no news of every account' do
    stale = create(:crm_lead_mark)
    travel_to(5.days.ago) { stale.change_temperature!('hot') }
    fresh = create(:crm_lead_mark)
    fresh.change_temperature!('hot')

    described_class.perform_now

    expect(stale.reload.temperature).to eq('warm')
    expect(fresh.reload.temperature).to eq('hot')
  end
end
