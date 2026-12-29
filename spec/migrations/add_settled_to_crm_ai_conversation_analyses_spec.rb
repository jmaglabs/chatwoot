# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270308100000_add_settled_to_crm_ai_conversation_analyses')

RSpec.describe AddSettledToCrmAiConversationAnalyses do
  let(:account) { create(:account) }

  def analysis(status)
    conversation = create(:conversation, account: account)
    conversation.update_columns(status: status) # rubocop:disable Rails/SkipsModelValidations
    CrmAiConversationAnalysis.create!(account: account, conversation: conversation, situation: 'needs_reply', analyzed_at: 2.days.ago)
  end

  it 'no longer counts the readings of conversations that were already resolved' do
    resolved = analysis(:resolved)
    others = [analysis(:open), analysis(:snoozed)]

    ActiveRecord::Migration.suppress_messages { described_class.new.settle_resolved }

    expect(resolved.reload).to have_attributes(settled_at: be_present, settled_by_id: nil)
    expect(resolved).to be_outdated
    expect(others.map { |item| item.reload.settled_at }).to all(be_nil)
    expect(CrmAiConversationAnalysis.pending_conversations(account, account.conversations)).to contain_exactly(others.last.conversation)
  end
end
