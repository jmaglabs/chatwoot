require 'rails_helper'

RSpec.describe ActivityLog::EventTexts do
  let(:account) { create(:account, locale: 'pt_BR') }
  let!(:ana) { create(:user, account: account, name: 'Ana') }
  let!(:ana_paula) { create(:user, account: account, name: 'Ana Paula') }
  let(:conversation) { create(:conversation, account: account) }

  def text(key, **)
    I18n.t("conversations.activity.#{key}", locale: :pt_BR, **)
  end

  def line(content)
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :activity, content: content)
  end

  def actor(content)
    described_class.new(account).actor(content)
  end

  def filtered(who, id = nil)
    described_class.new(account).filters.fetch(who).call(Message.where(conversation: conversation, message_type: :activity), id).pluck(:content)
  end

  it 'reads the person who did it, the longest name first' do
    expect(actor(text('status.open', user_name: 'Ana Paula'))).to have_attributes(type: 'person', id: ana_paula.id)
    expect(actor(text('status.resolved', user_name: 'Ana'))).to have_attributes(type: 'person', id: ana.id)
    expect(actor(text('status.open', user_name: 'Anastácia'))).to be_nil
  end

  it 'reads what the system did by itself' do
    expect(actor(text('status.contact_resolved', contact_name: 'Ana'))).to have_attributes(type: 'automation')
    expect(actor(text('auto_resolve.not_sent_due_to_messaging_window'))).to have_attributes(type: 'automation')
  end

  it 'filters the lines the same way' do
    own = text('status.open', user_name: 'Ana')
    other = text('status.open', user_name: 'Ana Paula')
    automatic = text('status.contact_resolved', contact_name: 'Bia')
    [own, other, automatic].each { |content| line(content) }

    expect(filtered(:people)).to contain_exactly(own, other)
    expect(filtered(:people, ana_paula.id)).to eq([other])
    expect(filtered(:automation)).to eq([automatic])
  end
end
