require 'rails_helper'

RSpec.describe MacroRun do
  let(:account) { create(:account) }
  let!(:run) { create(:macro_run, account: account) }

  it 'keeps one active run of a macro in a conversation' do
    expect(described_class.start(macro: run.macro, conversation: run.conversation, user: run.user)).to be_nil
    expect(described_class.start(macro: run.macro, conversation: create(:conversation, account: account), user: run.user)).to be_present
  end

  it 'tells the people who see the inbox when the wait begins, moves or ends' do
    member = create(:inbox_member, inbox: run.conversation.inbox, user: create(:user, account: account, role: :agent)).user
    outsider = create(:user, account: account, role: :agent)
    clear_enqueued_jobs

    run.finish!(:cancelled, 'customer_replied')

    tokens, event, data = enqueued_jobs.find { |job| job['job_class'] == 'ActionCableBroadcastJob' }['arguments']
    expect(event).to eq('macro_run.updated')
    expect(tokens).to include(member.pubsub_token, run.user.pubsub_token)
    expect(tokens).not_to include(outsider.pubsub_token)
    expect(data).to include('account_id' => account.id, 'conversation_id' => run.conversation.display_id)
  end

  it 'does not tell a member whose role does not open the conversation' do
    role = create(:custom_role, account: account, permissions: ['conversation_participating_manage'])
    limited = create(:user, account: account, role: :agent)
    limited.account_users.find_by(account: account).update!(custom_role: role)
    create(:inbox_member, inbox: run.conversation.inbox, user: limited)
    clear_enqueued_jobs

    run.finish!(:cancelled, 'customer_replied')

    tokens = enqueued_jobs.find { |job| job['arguments'][1] == 'macro_run.updated' }['arguments'].first
    expect(tokens).not_to include(limited.pubsub_token)
  end

  it 'goes away with the conversation' do
    run.conversation.destroy!
    expect(described_class.exists?(run.id)).to be(false)
  end
end
