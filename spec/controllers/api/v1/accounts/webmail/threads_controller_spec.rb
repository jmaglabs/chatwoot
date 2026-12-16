require 'rails_helper'

RSpec.describe 'Webmail threads API', :webmail, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_email, account: account).inbox }
  let(:other_inbox) { create(:channel_email, account: account).inbox }
  let(:path) { webmail_path(account, 'threads') }

  before { create(:inbox_member, user: agent, inbox: inbox) }

  def set_mail_date(thread, date)
    thread.messages.where(message_type: :incoming).find_each do |message|
      message.update_columns(content_attributes: message.content_attributes.merge('email' => { 'date' => date })) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def list(user, params = {})
    get path, params: params, headers: user.create_new_auth_token, as: :json
  end

  describe 'GET /webmail/threads' do
    it 'rejects unauthenticated requests and users of other accounts' do
      get path, as: :json
      expect(response).to have_http_status(:unauthorized)

      list(create(:user, account: create(:account)))
      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists open threads with incoming mail in Entrada, newest first' do
      older = create_webmail_thread(inbox: inbox, at: 3.hours.ago)
      newer = create_webmail_thread(inbox: inbox, at: 1.hour.ago, status: :pending)
      create_webmail_thread(inbox: inbox, status: :resolved)
      create_webmail_thread(inbox: inbox, incoming: false, outgoing: true)
      MailboxThreadState.move!(conversation: create_webmail_thread(inbox: inbox), folder: 'spam')
      MailboxThreadState.move!(conversation: create_webmail_thread(inbox: inbox), folder: 'trash')
      create(:conversation, account: account, inbox: create(:inbox, account: account))

      list(admin)

      expect(response).to have_http_status(:ok)
      expect(payload_ids).to eq([newer.display_id, older.display_id])
      expect(response.parsed_body['meta']).to include('total' => 2, 'page' => 1, 'per_page' => 25)
    end

    it 'dates and orders threads by the Date header of the email, not the import time' do
      imported_at = 10.minutes.ago
      old_mail = create_webmail_thread(inbox: inbox, at: imported_at)
      new_mail = create_webmail_thread(inbox: inbox, at: imported_at - 1.minute)
      future = create_webmail_thread(inbox: inbox, at: imported_at - 2.minutes)
      broken = create_webmail_thread(inbox: inbox, at: 3.days.ago)
      old_date = 2.days.ago.change(usec: 0)
      new_date = 1.day.ago.change(usec: 0)
      set_mail_date(old_mail, old_date.in_time_zone('America/Sao_Paulo').iso8601(3))
      set_mail_date(new_mail, new_date.iso8601(3))
      set_mail_date(future, 2.days.from_now.iso8601(3))
      set_mail_date(broken, 'yesterday at noon')

      list(admin)

      rows = response.parsed_body['payload'].index_by { |row| row['id'] }
      expect(payload_ids).to eq([future.display_id, new_mail.display_id, old_mail.display_id, broken.display_id])
      expect(rows[old_mail.display_id]['last_message_at']).to eq(old_date.to_i)
      expect(rows[new_mail.display_id]['last_message_at']).to eq(new_date.to_i)
      expect(rows[future.display_id]['last_message_at']).to eq(future.messages.first.created_at.to_i)
      expect(rows[broken.display_id]['last_message_at']).to eq(broken.messages.first.created_at.to_i)
    end

    it 'returns the row details without leaking other users stars' do
      label = create(:label, account: account, title: 'billing')
      thread = create_webmail_thread(inbox: inbox, subject: 'Invoice 42', content: "Hello   there,\nplease see the invoice")
      thread.update_labels([label.title])
      create(:message, :with_attachment, account: account, inbox: inbox, conversation: thread, message_type: :incoming)
      create(:mailbox_star, account: account, user: agent, conversation: thread)

      list(agent)
      row = response.parsed_body['payload'].first

      expect(row).to include('id' => thread.display_id, 'subject' => 'Invoice 42', 'unread' => true, 'has_attachments' => true,
                             'starred' => true, 'labels' => ['billing'], 'inbox_id' => inbox.id, 'inbox_name' => inbox.name,
                             'messages_count' => 2, 'mailbox_folder' => nil, 'status' => 'open')
      expect(row['contact']).to include('id' => thread.contact.id, 'email' => thread.contact.email)

      list(admin)
      expect(response.parsed_body['payload'].first['starred']).to be(false)
    end

    it 'builds a plain text snippet from the latest message' do
      thread = create_webmail_thread(inbox: inbox, content: 'First message')
      create(:message, account: account, inbox: inbox, conversation: thread, message_type: :outgoing,
                       content: "Latest\n\nreply #{'word ' * 60}")
      create(:message, account: account, inbox: inbox, conversation: thread, message_type: :outgoing, private: true, content: 'Secret note')

      list(admin)
      snippet = response.parsed_body['payload'].first['snippet']

      expect(snippet).to start_with('Latest reply word')
      expect(snippet.length).to be <= 140
      expect(snippet).not_to include('Secret')
    end

    it 'reports read threads as read' do
      create_webmail_thread(inbox: inbox, read: true)

      list(admin)
      expect(response.parsed_body['payload'].first['unread']).to be(false)
    end

    it 'shows only the current user stars in Com estrela and hides trashed threads' do
      starred = create_webmail_thread(inbox: inbox, status: :resolved)
      trashed = create_webmail_thread(inbox: inbox)
      create(:mailbox_star, account: account, user: agent, conversation: starred)
      create(:mailbox_star, account: account, user: agent, conversation: trashed)
      create(:mailbox_star, account: account, user: admin, conversation: create_webmail_thread(inbox: inbox))
      MailboxThreadState.move!(conversation: trashed, folder: 'trash')

      list(agent, folder: 'starred')
      expect(payload_ids).to eq([starred.display_id])
    end

    it 'lists threads with outgoing mail in Enviados ordered by the last outgoing message' do
      first = create_webmail_thread(inbox: inbox, incoming: false, outgoing: true, at: 3.hours.ago)
      second = create_webmail_thread(inbox: inbox, outgoing: true, status: :resolved, at: 2.hours.ago)
      create(:message, account: account, inbox: inbox, conversation: first, message_type: :incoming, created_at: 1.minute.ago)
      create_webmail_thread(inbox: inbox)
      MailboxThreadState.move!(conversation: create_webmail_thread(inbox: inbox, outgoing: true), folder: 'trash')

      list(admin, folder: 'sent')
      expect(payload_ids).to eq([second.display_id, first.display_id])
    end

    it 'lists resolved threads outside spam and trash in Arquivados' do
      archived = create_webmail_thread(inbox: inbox, status: :resolved)
      MailboxThreadState.move!(conversation: create_webmail_thread(inbox: inbox, status: :resolved), folder: 'spam')
      create_webmail_thread(inbox: inbox)

      list(admin, folder: 'archived')
      expect(payload_ids).to eq([archived.display_id])
    end

    it 'lists Spam and Lixeira from the shared mailbox state' do
      spam = create_webmail_thread(inbox: inbox)
      trash = create_webmail_thread(inbox: inbox, status: :resolved)
      MailboxThreadState.move!(conversation: spam, folder: 'spam', user: admin)
      MailboxThreadState.move!(conversation: trash, folder: 'trash', user: admin)

      list(agent, folder: 'spam')
      expect(payload_ids).to eq([spam.display_id])
      expect(response.parsed_body['payload'].first['mailbox_folder']).to eq('spam')

      list(agent, folder: 'trash')
      expect(payload_ids).to eq([trash.display_id])
    end

    it 'keeps a thread in Lixeira when a new email arrives' do
      trashed = create_webmail_thread(inbox: inbox, status: :resolved)
      MailboxThreadState.move!(conversation: trashed, folder: 'trash')
      create(:message, account: account, inbox: inbox, conversation: trashed, message_type: :incoming, content: 'One more thing')

      list(admin)
      expect(payload_ids).to be_empty

      list(admin, folder: 'trash')
      expect(payload_ids).to eq([trashed.display_id])
    end

    it 'filters by label outside spam and trash' do
      create(:label, account: account, title: 'vip')
      tagged = create_webmail_thread(inbox: inbox, status: :resolved)
      tagged.update_labels(['vip'])
      hidden = create_webmail_thread(inbox: inbox)
      hidden.update_labels(['vip'])
      MailboxThreadState.move!(conversation: hidden, folder: 'trash')
      create_webmail_thread(inbox: inbox)

      list(admin, folder: 'all', label: 'vip')
      expect(payload_ids).to eq([tagged.display_id])
    end

    it 'searches subject, contact and message content with literal wildcards' do
      by_subject = create_webmail_thread(inbox: inbox, subject: 'Discount of 100% today', at: 4.hours.ago)
      by_contact = create_webmail_thread(inbox: inbox, contact: create(:contact, account: account, name: 'Maria Souza', email: 'maria@acme.test'),
                                         at: 3.hours.ago)
      by_content = create_webmail_thread(inbox: inbox, content: 'The tracking code is XJ-889', at: 2.hours.ago)
      create_webmail_thread(inbox: inbox, subject: 'Discount of 1000 today', at: 1.hour.ago)

      list(admin, q: '100%')
      expect(payload_ids).to eq([by_subject.display_id])

      list(admin, q: 'souza')
      expect(payload_ids).to eq([by_contact.display_id])

      list(admin, q: 'acme.test')
      expect(payload_ids).to eq([by_contact.display_id])

      list(admin, q: 'xj-889')
      expect(payload_ids).to eq([by_content.display_id])
    end

    it 'filters by an accessible email inbox' do
      own = create_webmail_thread(inbox: inbox)
      other = create_webmail_thread(inbox: other_inbox)

      list(admin, inbox_id: other_inbox.id)
      expect(payload_ids).to eq([other.display_id])

      list(agent)
      expect(payload_ids).to eq([own.display_id])

      list(agent, inbox_id: other_inbox.id)
      expect(response).to have_http_status(:not_found)
    end

    it 'paginates' do
      stub_const('Api::V1::Accounts::Webmail::BaseController::PER_PAGE', 2)
      threads = Array.new(3) { |index| create_webmail_thread(inbox: inbox, at: (index + 1).hours.ago) }

      list(admin, page: 2)
      expect(payload_ids).to eq([threads.last.display_id])
      expect(response.parsed_body['meta']).to include('total' => 3, 'page' => 2, 'per_page' => 2)
    end

    it 'rejects unknown folders' do
      list(admin, folder: 'drafts')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq(I18n.t('webmail.errors.invalid_folder'))
    end

    it 'loads a page with a fixed number of queries' do
      create_webmail_thread(inbox: inbox, outgoing: true)
      list(admin)
      queries_for_one = count_queries { list(admin) }
      expect(queries_for_one).to be > 3

      3.times { create_webmail_thread(inbox: other_inbox, outgoing: true) }
      expect(count_queries { list(admin) }).to eq(queries_for_one)
    end
  end

  describe 'GET /webmail/threads/:id' do
    it 'returns the thread with its messages and private notes, oldest first, without activity' do
      thread = create_webmail_thread(inbox: inbox, subject: 'Order 7', outgoing: true, at: 2.hours.ago)
      note = create(:message, account: account, inbox: inbox, conversation: thread, message_type: :outgoing, private: true, content: 'Internal')
      create(:message, account: account, inbox: inbox, conversation: thread, message_type: :activity, content: 'Assigned')

      get "#{path}/#{thread.display_id}", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['thread']).to include('id' => thread.display_id, 'subject' => 'Order 7', 'inbox_email' => inbox.channel.email,
                                        'can_delete' => false)
      expect(body['messages'].pluck('message_type')).to eq([0, 1, 1])
      expect(body['messages'].last).to include('id' => note.id, 'private' => true)
      expect(body['messages'].first['sender']).to include('email' => thread.contact.email)
    end

    it 'orders the messages of a thread by the Date header of each email' do
      thread = create_webmail_thread(inbox: inbox, at: 5.minutes.ago)
      first = thread.messages.first
      reply = create(:message, account: account, inbox: inbox, conversation: thread, message_type: :incoming, created_at: 6.minutes.ago)
      first.update_columns(content_attributes: { email: { date: '2026-12-15T10:00:00.000Z' } }) # rubocop:disable Rails/SkipsModelValidations
      reply.update_columns(content_attributes: { email: { date: '2026-12-15T11:00:00.000Z' } }) # rubocop:disable Rails/SkipsModelValidations

      get "#{path}/#{thread.display_id}", headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body['messages'].pluck('id')).to eq([first.id, reply.id])
    end

    it 'returns 404 outside the user inboxes and for non email conversations' do
      hidden = create_webmail_thread(inbox: other_inbox)
      chat = create(:conversation, account: account, inbox: create(:inbox, account: account))

      get "#{path}/#{hidden.display_id}", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      get "#{path}/#{chat.display_id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      get "#{path}/#{hidden.display_id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end

    it 'lets administrators delete only from the trash' do
      thread = create_webmail_thread(inbox: inbox)
      MailboxThreadState.move!(conversation: thread, folder: 'trash')

      get "#{path}/#{thread.display_id}", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body.dig('thread', 'can_delete')).to be(true)
    end
  end

  describe 'DELETE /webmail/threads/:id' do
    let(:thread) { create_webmail_thread(inbox: inbox) }

    it 'deletes a trashed thread for administrators with the existing delete service' do
      MailboxThreadState.move!(conversation: thread, folder: 'trash')

      expect do
        delete "#{path}/#{thread.display_id}", headers: admin.create_new_auth_token, as: :json
      end.to have_enqueued_job(DeleteObjectJob)
      expect(response).to have_http_status(:ok)
    end

    it 'refuses threads outside the trash' do
      MailboxThreadState.move!(conversation: thread, folder: 'spam')

      expect do
        delete "#{path}/#{thread.display_id}", headers: admin.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(DeleteObjectJob)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq(I18n.t('webmail.errors.delete_only_from_trash'))
    end

    it 'refuses agents' do
      MailboxThreadState.move!(conversation: thread, folder: 'trash')

      expect do
        delete "#{path}/#{thread.display_id}", headers: agent.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(DeleteObjectJob)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  def count_queries(&)
    count = 0
    counter = lambda { |_name, _start, _finish, _id, payload|
      count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:sql].match?(/\A\s*(BEGIN|COMMIT|SAVEPOINT|RELEASE)/i)
    }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
    count
  end
end
