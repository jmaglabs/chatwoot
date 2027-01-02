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

  it 'deletes a limited number of rows at a time' do
    relation = ShortLinkClick.all
    allow(ShortLinkClick).to receive(:where).and_return(relation)
    allow(relation).to receive(:limit).and_call_original

    described_class.perform_now

    expect(relation).to have_received(:limit).with(10_000)
  end

  it 'runs every hour, in the queue of the scheduled jobs' do
    entry = YAML.load_file(Rails.root.join('config/schedule.yml')).fetch('prune_short_link_clicks_job')

    expect(entry).to eq('cron' => '43 * * * *', 'class' => described_class.name, 'queue' => 'scheduled_jobs')
    expect(described_class.new.queue_name).to eq('scheduled_jobs')
  end
end
