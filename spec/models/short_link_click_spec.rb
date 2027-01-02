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

  describe 'leaving' do
    let(:other) { create(:short_link) }

    before do
      5.times { described_class.record(link, visit) }
      described_class.record(other, visit)
    end

    # What the block answered, and in how many commands the openings were deleted.
    def deletes_of(&)
      statements = []
      listener = ->(*, payload) { statements << payload[:sql] if payload[:sql].start_with?('DELETE FROM "short_link_clicks"') }
      done = ActiveSupport::Notifications.subscribed(listener, 'sql.active_record', &)
      [done, statements.size]
    end

    it 'leaves after its link, in a job of its own: the link is deleted at once' do
      expect { link.destroy! }.to have_enqueued_job(ShortLinks::ForgetClicksJob).with('short_link_id', link.id).on_queue('low')
      expect(described_class.where(short_link_id: link.id).count).to eq(5)

      perform_enqueued_jobs(only: ShortLinks::ForgetClicksJob)

      expect(described_class.pluck(:short_link_id)).to eq([other.id])
    end

    it 'has no foreign key to the links, which would delete millions of rows in one command' do
      expect(described_class.connection.foreign_keys(described_class.table_name)).to be_empty
    end

    it 'is deleted in parts, and only what was asked' do
      stub_const('ShortLinkClick::FORGET_BATCH', 2)

      expect(deletes_of { described_class.forget(described_class.where(short_link_id: link.id)) }).to eq([true, 3])
      expect(described_class.pluck(:short_link_id)).to eq([other.id])
    end

    it 'stops when its time is over, and says that there is more' do
      stub_const('ShortLinkClick::FORGET_BATCH', 2)

      expect(deletes_of { described_class.forget(described_class.all, budget: 0.seconds) }).to eq([false, 1])
      expect(described_class.count).to eq(4)
    end

    it 'takes one command when there is little to delete' do
      expect(deletes_of { described_class.forget(described_class.all) }).to eq([true, 1])
      expect(described_class.count).to eq(0)
    end
  end
end
