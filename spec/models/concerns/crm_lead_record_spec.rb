require 'rails_helper'

RSpec.describe CrmLeadRecord do
  let(:account) { create(:account) }
  let(:mark) { create(:crm_lead_mark, account: account, contact: create(:contact, account: account)) }

  it 'keeps only the record fields and tidies the texts' do
    mark.update_record!(interest: "  Plano\n anual ", next_step: ' ', status: 'lost', estimated_value_cents: 0)

    expect(mark.reload).to have_attributes(interest: 'Plano anual', next_step: nil, status: 'new', estimated_value_cents: 0)
  end

  it 'refuses a negative or too large value and long texts' do
    expect { mark.update_record!(estimated_value_cents: -5) }.to raise_error(ActiveRecord::RecordInvalid)
    mark.reload
    expect { mark.update_record!(estimated_value_cents: CrmLeadRecord::MAX_VALUE_CENTS + 1) }.to raise_error(ActiveRecord::RecordInvalid)
    mark.reload
    expect { mark.update_record!(interest: 'a' * 256) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'finds the open leads whose next step is late' do
    late = mark.tap { |record| record.update_record!(next_step_at: 1.day.ago) }
    create(:crm_lead_mark, account: account, contact: create(:contact, account: account), next_step_at: 1.day.from_now)
    won = create(:crm_lead_mark, account: account, contact: create(:contact, account: account), next_step_at: 1.day.ago)
    won.change_status!('customer')

    expect(CrmLeadMark.next_step_overdue).to contain_exactly(late)
    expect(late.next_step_overdue?).to be(true)
    expect(won.next_step_overdue?).to be(false)
  end
end
