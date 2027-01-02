require 'rails_helper'

RSpec.describe ShortLinkClick do
  let(:link) { create(:short_link) }
  let(:visit) { instance_double(ShortLinks::Visit, counts?: true, referrer_host: 'social.example', device: 'mobile') }
  let(:noon) { Time.utc(2031, 5, 20, 12) }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  it 'keeps one row per opening, with the site and the device, and adds to the total of the link' do
    travel_to(noon) do
      expect { 2.times { described_class.record(link, visit) } }.to change(described_class, :count).by(2)
    end

    expect(described_class.last).to have_attributes(short_link_id: link.id, account_id: link.account_id, referrer_host: 'social.example',
                                                    device: 'mobile', created_at: noon)
    expect(link.reload).to have_attributes(clicks_count: 2, last_clicked_at: noon)
  end

  it 'keeps nothing about who opened' do
    expect(described_class.column_names).to contain_exactly('id', 'short_link_id', 'account_id', 'referrer_host', 'device', 'created_at')
  end

  it 'is not a change in the link' do
    link.update_columns(updated_at: noon) # rubocop:disable Rails/SkipsModelValidations

    expect { described_class.record(link, visit) }.not_to(change { link.reload.updated_at })
  end

  it 'does not count what is not a person opening' do
    quiet = instance_double(ShortLinks::Visit, counts?: false)

    expect { described_class.record(link, quiet) }.not_to change(described_class, :count)
    expect(link.reload).to have_attributes(clicks_count: 0, last_clicked_at: nil)
  end

  it 'never stops the link from opening when the count fails' do
    allow(described_class).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'the table is away')
    allow(Rails.logger).to receive(:warn)

    expect(described_class.record(link, visit)).to be_nil
    expect(Rails.logger).to have_received(:warn).with('Short link click not counted (ActiveRecord::StatementInvalid)')
    expect(link.reload.clicks_count).to eq(0)
  end

  it 'leaves with the link' do
    described_class.record(link, visit)

    expect { link.destroy! }.to change(described_class, :count).by(-1)
  end
end
