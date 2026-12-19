require 'rails_helper'

RSpec.describe CrmCompanyMemory do
  let(:account) { create(:account) }

  def errors_of(**attributes)
    build(:crm_company_memory, account: account, **attributes).tap(&:valid?).errors
  end

  it 'needs a short text, kept in one line' do
    expect(create(:crm_company_memory, account: account, content: "  Fale de\n\nvocê. ").content).to eq('Fale de você.')
    expect(errors_of(content: ' ')[:content]).to eq([described_class.error_text(:content_blank)])
    expect(errors_of(content: 'a' * 301)[:content]).to eq([described_class.error_text(:content_long)])
  end

  it 'refuses a date that does not exist instead of always holding' do
    expect(errors_of(valid_until: '31/02/2027')[:valid_until]).to eq([described_class.error_text(:valid_until_invalid)])
    expect(%w[infinity -infinity 99999-01-01].map { |date| errors_of(valid_until: date).attribute_names }).to all(eq([:valid_until]))
    expect(errors_of(valid_until: '')).to be_empty
  end

  it 'has a limit of facts per account' do
    stub_const("#{described_class}::MAX_PER_ACCOUNT", 1)
    fact = create(:crm_company_memory, account: account)

    expect(errors_of[:base]).to eq([described_class.error_text(:too_many)])
    expect(fact.update(active: false)).to be(true)
    expect(build(:crm_company_memory)).to be_valid
  end

  it 'holds through the last day in the timezone of the account' do
    account.update!(reporting_timezone: 'America/Sao_Paulo')
    fact = create(:crm_company_memory, account: account, valid_until: '2026-12-31')

    # 23:30 of 31/12 in São Paulo, already 1/1 in UTC.
    travel_to(Time.utc(2027, 1, 1, 2, 30)) do
      expect(fact).not_to be_expired
      expect(described_class.in_use(account)).to eq([fact])
    end
    travel_to(Time.utc(2027, 1, 1, 3, 1)) do
      expect(fact).to be_expired
      expect(described_class.in_use(account)).to be_empty
    end
  end

  it 'uses only what is on, of the account, oldest first' do
    second = create(:crm_company_memory, account: account)
    first = create(:crm_company_memory, account: account, created_at: 1.day.ago)
    create(:crm_company_memory, account: account, active: false)
    create(:crm_company_memory)

    expect(described_class.in_use(account)).to eq([first, second])
  end

  it 'goes away with the account and outlives who wrote it' do
    author = create(:user, account: account)
    fact = create(:crm_company_memory, account: account, created_by: author, updated_by: author)

    User.where(id: author.id).delete_all
    expect(fact.reload).to have_attributes(created_by_id: nil, updated_by_id: nil)
  end
end
