# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270107100000_add_ai_reply_limit_to_inboxes')

RSpec.describe AddAiReplyLimitToInboxes do
  subject(:migration) { described_class.new }

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  # The rollback brings the old table back: the queries prepared here would fail in the specs that run after.
  after do
    Inbox.reset_column_information
    ActiveRecord::Base.connection.clear_cache!
  end

  def link(limit, **attributes)
    create(:crm_ai_agent, account: account, max_replies_per_conversation: limit, **attributes).tap do |agent|
      agent.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end

  def limit_after_migration(item = inbox)
    ActiveRecord::Migration.suppress_messages do
      migration.down
      migration.up
    end
    Inbox.reset_column_information
    Inbox.find(item.id).ai_reply_limit
  end

  it 'gives the inbox the limit of its triage agent' do
    link(5)
    link(40, role: 'triage')

    expect(limit_after_migration).to eq(40)
  end

  it 'uses the oldest agent when there is no triage' do
    link(5)
    link(40)

    expect(limit_after_migration).to eq(5)
  end

  it 'prefers the agent that is on, the one answering today' do
    link(40, role: 'triage', enabled: false)
    link(5)

    expect(limit_after_migration).to eq(5)
  end

  it 'keeps 20 in an inbox without agents and writes no audit' do
    other = create(:inbox, account: account)
    link(7)

    expect { expect(limit_after_migration(other)).to eq(20) }.not_to change(Audited::Audit, :count)
    expect(Inbox.find(inbox.id).ai_reply_limit).to eq(7)
  end
end
