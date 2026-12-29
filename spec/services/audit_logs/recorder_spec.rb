require 'rails_helper'

RSpec.describe AuditLogs::Recorder do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  describe '.sign_in' do
    it 'records one entry per account of the user' do
      other_account = create(:account)
      create(:account_user, account: other_account, user: user)
      request = instance_double(ActionDispatch::Request, remote_ip: '203.0.113.9', uuid: 'req-1')

      described_class.sign_in(user, request)

      audits = Audited::Audit.where(auditable: user, action: 'sign_in')
      expect(audits.pluck(:associated_id)).to contain_exactly(account.id, other_account.id)
      expect(audits.first).to have_attributes(user: user, remote_address: '203.0.113.9', audited_changes: {})
    end

    it 'stores a super admin sign in as a User entry' do
      super_admin = create(:super_admin)
      create(:account_user, account: account, user: super_admin)

      described_class.sign_in(super_admin, nil)

      audit = Audited::Audit.find_by(auditable_id: super_admin.id, action: 'sign_in')
      expect(audit).to have_attributes(auditable_type: 'User', associated_id: account.id)
    end
  end

  describe '.with_actor' do
    it 'credits changes made inside a job to the original user and IP' do
      inbox = create(:inbox, account: account)

      described_class.with_actor(user, '198.51.100.7') { inbox.destroy! }

      audit = Audited::Audit.find_by(auditable_type: 'Inbox', auditable_id: inbox.id, action: 'destroy')
      expect(audit).to have_attributes(user: user, remote_address: '198.51.100.7', associated: account)
      expect(Audited.store[:audited_user]).to be_nil
    end
  end

  describe '.message_deleted' do
    it 'keeps where the message was, never what it said' do
      conversation = create(:conversation, account: account)
      message = create(:message, account: account, conversation: conversation, content: 'segredo', private: true)

      described_class.message_deleted(message, user, '198.51.100.7')

      audit = Audited::Audit.find_by(auditable_type: 'Message', auditable_id: message.id, action: 'destroy')
      expect(audit).to have_attributes(user: user, associated: account, remote_address: '198.51.100.7')
      expect(audit.audited_changes).to eq('display_id' => conversation.display_id, 'private' => true)
    end
  end

  describe '.comment_moderated' do
    it 'keeps where the comment was, never the text nor who wrote it' do
      post = create(:instagram_post, inbox: create(:inbox, account: account))
      comment = create(:instagram_comment, instagram_post: post, text: 'segredo')

      described_class.comment_moderated(comment, user, '198.51.100.7', action: 'hide')

      audit = Audited::Audit.find_by(auditable_type: 'InstagramComment', auditable_id: comment.id)
      expect(audit).to have_attributes(user: user, action: 'hide', associated_id: comment.account_id,
                                       audited_changes: { 'inbox_id' => comment.inbox_id })
    end
  end
end
