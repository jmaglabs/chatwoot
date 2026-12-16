require 'rails_helper'

RSpec.describe Internal::PruneCrmLeadSourceEventsJob do
  it 'deletes deliveries older than 30 days and keeps the recent ones' do
    source = create(:crm_lead_source)
    old_event = create(:crm_lead_source_event, lead_source: source, created_at: 31.days.ago)
    recent_event = create(:crm_lead_source_event, lead_source: source, created_at: 29.days.ago)

    described_class.perform_now

    expect(CrmLeadSourceEvent.exists?(old_event.id)).to be(false)
    expect(CrmLeadSourceEvent.exists?(recent_event.id)).to be(true)
  end
end
