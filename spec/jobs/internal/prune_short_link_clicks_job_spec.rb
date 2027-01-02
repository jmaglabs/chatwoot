require 'rails_helper'

RSpec.describe Internal::PruneShortLinkClicksJob do
  let(:link) { create(:short_link) }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  def click(at)
    ShortLinkClick.create!(short_link_id: link.id, account_id: link.account_id, device: 'mobile', created_at: at)
  end

  it 'deletes the openings older than what the report keeps, and only those' do
    click(401.days.ago)
    kept = [click(399.days.ago), click(1.hour.ago)]
    link.update_columns(clicks_count: 3) # rubocop:disable Rails/SkipsModelValidations

    described_class.perform_now

    expect(ShortLinkClick.ids).to match_array(kept.map(&:id))
    expect(link.reload.clicks_count).to eq(3)
  end

  it 'deletes in parts, and leaves for the next run what its time did not reach' do
    stub_const('ShortLinkClick::FORGET_BATCH', 2)
    5.times { click(401.days.ago) }
    kept = click(1.hour.ago)

    stub_const("#{described_class}::BUDGET", 0.seconds)
    described_class.perform_now
    expect(ShortLinkClick.count).to eq(4)

    stub_const("#{described_class}::BUDGET", 10.minutes)
    described_class.perform_now
    expect(ShortLinkClick.ids).to eq([kept.id])
  end

  it 'ends well before its next run' do
    expect(described_class::BUDGET).to be <= 15.minutes
  end

  it 'runs every hour, in the queue of the scheduled jobs' do
    entry = YAML.load_file(Rails.root.join('config/schedule.yml')).fetch('prune_short_link_clicks_job')

    expect(entry).to eq('cron' => '43 * * * *', 'class' => described_class.name, 'queue' => 'scheduled_jobs')
    expect(described_class.new.queue_name).to eq('scheduled_jobs')
  end
end
