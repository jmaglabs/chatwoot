require 'rails_helper'

RSpec.describe ShortLinks::ForgetClicksJob do
  let(:link) { create(:short_link) }
  let(:other) { create(:short_link) }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  def click(of)
    ShortLinkClick.create!(short_link_id: of.id, account_id: of.account_id, device: 'mobile', created_at: Time.current)
  end

  before do
    2.times { click(link) }
    click(other)
  end

  it 'deletes the openings of one link, and of no other' do
    sibling = create(:short_link, account: link.account)
    click(sibling)

    described_class.perform_now('short_link_id', link.id)

    expect(ShortLinkClick.pluck(:short_link_id)).to contain_exactly(other.id, sibling.id)
  end

  it 'deletes the openings of every link of one account, and of no other' do
    click(create(:short_link, account: link.account))

    described_class.perform_now('account_id', link.account_id)

    expect(ShortLinkClick.pluck(:short_link_id)).to eq([other.id])
  end

  it 'deletes nothing when it is asked by anything else' do
    ['id', 'device', 'created_at', '1=1) OR (1', '', nil].each { |owner| described_class.perform_now(owner, link.id) }

    expect(ShortLinkClick.count).to eq(3)
  end

  it 'goes on in another run when its time was not enough' do
    allow(ShortLinkClick).to receive(:forget).and_return(false)

    expect { described_class.perform_now('short_link_id', link.id) }.to have_enqueued_job(described_class).with('short_link_id', link.id)
  end

  it 'ends when nothing is left' do
    expect { described_class.perform_now('short_link_id', link.id) }.not_to have_enqueued_job(described_class)
    expect(ShortLinkClick.where(short_link_id: link.id)).not_to exist
  end

  it 'waits in a queue that the workers of the product read, behind what is urgent' do
    expect(described_class.new.queue_name).to eq('low')
    expect(Rails.root.join('config/sidekiq.yml').read).to match(/^  - low$/)
  end
end
