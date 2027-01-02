require 'rails_helper'

RSpec.describe ShortLinkClick do
  let(:link) { create(:short_link) }
  let(:visit) { instance_double(ShortLinks::Visit, counts?: true, referrer_host: 'social.example', device: 'mobile') }
  let(:noon) { Time.utc(2031, 5, 20, 12) }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  it 'keeps one row per opening, with the site and the device, and adds to the total of the link' do
    travel_to(noon) do
      expect { 2.times { expect(described_class.record(link, visit)).to be(true) } }.to change(described_class, :count).by(2)
    end

    expect(described_class.last).to have_attributes(short_link_id: link.id, account_id: link.account_id, referrer_host: 'social.example',
                                                    device: 'mobile', created_at: noon)
    expect(link.reload).to have_attributes(clicks_count: 2, last_clicked_at: noon)
  end

  it 'leaves the ways of finding an opening as every model has them' do
    described_class.record(link, visit)

    expect(described_class.take).to have_attributes(short_link_id: link.id)
  end

  it 'keeps nothing about who opened' do
    expect(described_class.column_names).to contain_exactly('id', 'short_link_id', 'account_id', 'referrer_host', 'device', 'created_at')
  end

  it 'is not a change in the link' do
    link.update_columns(updated_at: noon) # rubocop:disable Rails/SkipsModelValidations

    expect { described_class.record(link, visit) }.not_to(change { link.reload.updated_at })
  end

  it 'does not count what is not a person opening, which opens the link all the same' do
    quiet = instance_double(ShortLinks::Visit, counts?: false)

    expect { expect(described_class.record(link, quiet)).to be(true) }.not_to change(described_class, :count)
    expect(link.reload).to have_attributes(clicks_count: 0, last_clicked_at: nil)
  end

  describe 'a link with a limit of clicks' do
    let(:link) { create(:short_link, max_clicks: 2) }

    it 'opens for as many people as its limit, and not for one more' do
      expect(Array.new(4) { described_class.record(link, visit) }).to eq([true, true, false, false])

      expect(link.reload).to have_attributes(clicks_count: 2, state: 'limit_reached')
      expect(described_class.count).to eq(2)
    end

    it 'does not spend a click with what is not a person opening' do
      quiet = instance_double(ShortLinks::Visit, counts?: false)

      expect(Array.new(5) { described_class.record(link, quiet) }).to all(be(true))
      expect(link.reload.clicks_count).to eq(0)
      expect(Array.new(3) { described_class.record(link, visit) }).to eq([true, true, false])
    end

    it 'decides in the database, not in the copy it has: the last click goes to one opening only' do
      link.update!(max_clicks: 1)
      late = ShortLink.find(link.id)

      expect(described_class.record(link, visit)).to be(true)
      expect(late).to have_attributes(clicks_count: 0, open?: true)
      expect(described_class.record(late, visit)).to be(false)
      expect(link.reload.clicks_count).to eq(1)
      expect(described_class.count).to eq(1)
    end

    it 'follows the limit as it is now: more clicks when it was raised or taken away' do
      expect(Array.new(3) { described_class.record(link, visit) }).to eq([true, true, false])

      link.reload.update!(max_clicks: 3)
      expect(Array.new(2) { described_class.record(link, visit) }).to eq([true, false])

      link.reload.update!(max_clicks: nil)
      expect(described_class.record(link, visit)).to be(true)
      expect(link.reload.clicks_count).to eq(4)
    end
  end

  describe 'when the count fails' do
    before { allow(Rails.logger).to receive(:warn) }

    it 'still opens a link without a limit, which has nothing to keep' do
      allow(ShortLink).to receive(:take_click).and_raise(ActiveRecord::StatementInvalid, 'the table is away')

      expect(described_class.record(link, visit)).to be(true)
      expect(Rails.logger).to have_received(:warn).with('Short link click not counted (ActiveRecord::StatementInvalid)')
      expect(link.reload.clicks_count).to eq(0)
    end

    it 'does not open a link with a limit, and says that nobody knows whether the click fits' do
      link.update!(max_clicks: 5)
      allow(ShortLink).to receive(:take_click).and_raise(ActiveRecord::StatementInvalid, 'the table is away')

      expect(described_class.record(link, visit)).to be_nil
      expect(Rails.logger).to have_received(:warn).with('Short link click not counted (ActiveRecord::StatementInvalid)')
      expect(described_class.count).to eq(0)
    end

    it 'opens the link whose click was counted and only the row of the report was lost' do
      link.update!(max_clicks: 1)
      allow(described_class).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'the table is away')

      expect(described_class.record(link, visit)).to be(true)
      expect(Rails.logger).to have_received(:warn).with('Short link click left out of the report (ActiveRecord::StatementInvalid)')
      expect(link.reload).to have_attributes(clicks_count: 1, state: 'limit_reached')
      expect(described_class.record(link, visit)).to be(false)
    end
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
