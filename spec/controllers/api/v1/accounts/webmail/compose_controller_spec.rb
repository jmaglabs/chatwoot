require 'rails_helper'

RSpec.describe 'Webmail compose API', :webmail, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_email, account: account).inbox }
  let(:other_inbox) { create(:channel_email, account: account).inbox }
  let(:path) { webmail_path(account, 'compose') }
  let(:valid_params) { { inbox_id: inbox.id, to_emails: ['new.person@example.com'], subject: 'Proposal', content: 'Hello **there**' } }

  before { create(:inbox_member, user: agent, inbox: inbox) }

  def compose(params, user: agent, **)
    post path, params: params, headers: user.create_new_auth_token, **
  end

  def created_thread
    account.conversations.find_by!(display_id: response.parsed_body['id'])
  end

  it 'rejects unauthenticated requests and users of other accounts' do
    post path, params: valid_params, as: :json
    expect(response).to have_http_status(:unauthorized)

    compose(valid_params, user: create(:user, account: create(:account)), as: :json)
    expect(response).to have_http_status(:unauthorized)
  end

  it 'creates the contact and the thread for an unknown address' do
    expect { compose(valid_params, as: :json) }.to change(account.contacts, :count).by(1)

    expect(response).to have_http_status(:ok)
    thread = created_thread
    expect(thread.contact).to have_attributes(email: 'new.person@example.com', name: 'New Person')
    expect(thread).to have_attributes(inbox_id: inbox.id, assignee_id: agent.id, status: 'open')
    expect(thread.additional_attributes['mail_subject']).to eq('Proposal')
  end

  it 'sends the first outgoing email through the message builder' do
    compose(valid_params, as: :json)

    message = created_thread.messages.last
    expect(message).to have_attributes(message_type: 'outgoing', private: false, sender: agent, content: 'Hello **there**')
    expect(message.content_attributes['to_emails']).to eq(['new.person@example.com'])
    expect(message.content_attributes.dig('email', 'subject')).to eq('Proposal')
    expect(message.content_attributes.dig('email', 'html_content', 'full')).to include('<strong>there</strong>')
  end

  it 'reuses an existing contact and its contact inbox' do
    contact = create(:contact, account: account, email: 'known@example.com')
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'known@example.com')

    expect { compose(valid_params.merge(to_emails: 'Known@Example.com'), as: :json) }.not_to change(Contact, :count)

    expect(created_thread).to have_attributes(contact_id: contact.id, contact_inbox_id: contact_inbox.id)
  end

  it 'sends to every recipient with cc and bcc and creates contacts for unknown To addresses' do
    compose(valid_params.merge(to_emails: 'one@example.com, two@example.com', cc_emails: ['cc@example.com'],
                               bcc_emails: 'hidden@example.com'), as: :json)

    attributes = created_thread.messages.last.content_attributes
    expect(attributes).to include('to_emails' => %w[one@example.com two@example.com], 'cc_emails' => ['cc@example.com'],
                                  'bcc_emails' => ['hidden@example.com'])
    expect(account.contacts.pluck(:email)).to include('one@example.com', 'two@example.com')
    expect(account.contacts.pluck(:email)).not_to include('cc@example.com')
  end

  it 'sends attachments even without text' do
    file = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')

    compose(valid_params.merge(content: '', attachments: [file]))

    expect(response).to have_http_status(:ok)
    expect(created_thread.messages.last.attachments.count).to eq(1)
  end

  it 'removes the draft that was sent' do
    draft = create(:mailbox_draft, account: account, user: agent, inbox: inbox)

    compose(valid_params.merge(draft_id: draft.id), as: :json)

    expect(response).to have_http_status(:ok)
    expect(MailboxDraft.exists?(draft.id)).to be(false)
  end

  it 'does not send with a draft of another user' do
    draft = create(:mailbox_draft, account: account, user: admin)

    expect { compose(valid_params.merge(draft_id: draft.id), as: :json) }.not_to change(Conversation, :count)
    expect(response).to have_http_status(:not_found)
    expect(MailboxDraft.exists?(draft.id)).to be(true)
  end

  it 'sends nothing to who is in the blacklist, in any recipient field, and tells why', :aggregate_failures do
    ContactBlacklist.add!(create(:contact, account: account, email: 'known@example.com'))

    [{ to_emails: ['Known@example.com'] }, { cc_emails: ['known@example.com'] }, { bcc_emails: ['known@example.com'] }].each do |recipients|
      expect { compose(valid_params.merge(recipients), as: :json) }
        .to not_change(Message, :count).and(not_change(Conversation, :count))
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to be_present
    end
  end

  it 'returns 404 for inboxes the user cannot send from' do
    compose(valid_params.merge(inbox_id: other_inbox.id), as: :json)
    expect(response).to have_http_status(:not_found)

    compose(valid_params.merge(inbox_id: create(:inbox, account: account).id), user: admin, as: :json)
    expect(response).to have_http_status(:not_found)

    compose(valid_params.merge(inbox_id: other_inbox.id), user: admin, as: :json)
    expect(response).to have_http_status(:ok)
  end

  {
    missing_inbox: { inbox_id: nil },
    missing_recipient: { to_emails: [] },
    invalid_email: { cc_emails: ['not-an-email'] },
    missing_subject: { subject: '  ' },
    subject_too_long: { subject: 'a' * 999 },
    missing_content: { content: ' ' },
    too_many_recipients: { bcc_emails: Array.new(51) { |index| "person#{index}@example.com" } }
  }.each do |error, overrides|
    it "explains #{error} in plain words without sending" do
      expect { compose(valid_params.merge(overrides), as: :json) }.not_to change(Message, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq(I18n.t("webmail.errors.#{error}"))
    end
  end
end
