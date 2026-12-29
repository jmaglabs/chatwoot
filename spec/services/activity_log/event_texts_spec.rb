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

  it 'does not give the line of somebody who left to a person with the beginning of the name' do
    ana_paula.account_users.destroy_all
    lines = [text('status.open', user_name: 'Ana Paula'), text('labels.added', user_name: 'Ana Paula', labels: 'vip'),
             text('assignee.assigned', assignee_name: 'Ana', user_name: 'Carlos'), 'Ana Paula adicionou vip por Ana Paula']
    lines.each { |content| line(content) }

    expect(lines.map { |content| actor(content) }).to all(be_nil)
    expect(filtered(:people, ana.id)).to be_empty
    expect(filtered(:people)).to be_empty
  end

  it 'does not choose between two people with the same name' do
    other = create(:user, account: account, name: 'ANA')
    content = text('status.open', user_name: 'Ana')
    line(content)

    expect(actor(content)).to be_nil
    [ana.id, other.id, nil].each { |id| expect(filtered(:people, id)).to be_empty }
  end

  it 'gives every signed text to who signed it, in the list and in the filter' do
    people = [ana, ana_paula, create(:user, account: account, name: 'J. (Beto) +1')]
    values = { assignee_name: 'Ana', team_name: 'Ana', labels: 'por Ana', names: 'Ana', previous_name: 'Ana', sla_name: 'Ana', issue_id: 'A-1',
               new_priority: 'alta', old_priority: 'baixa', minutes: 5 }
    lines = %w[status.open priority.updated assignee.self_assigned assignee.idle_takeover assignee.assigned team.assigned_with_assignee
               labels.added co_assignees.removed sla.removed linear.issue_created muted].index_with do |key|
      people.map { |user| text(key, user_name: user.name, **values) }
    end
    lines.values.flatten.each { |content| line(content) }

    lines.each { |key, contents| expect(contents.map { |content| actor(content)&.id }).to eq(people.map(&:id)), key }
    expect(filtered(:people, ana.id)).to match_array(lines.values.map(&:first))
    expect(filtered(:people, ana_paula.id)).to match_array(lines.values.map(&:second))
    expect(filtered(:people)).to match_array(lines.values.flatten)
    expect(filtered(:automation)).to be_empty
  end

  it 'reads the automatic distribution as an automation' do
    by_rule = text('assignee.assigned', assignee_name: 'Ana', user_name: I18n.t('auto_assignment.default_policy_name', locale: :pt_BR))
    line(by_rule)

    expect(actor(by_rule)).to have_attributes(type: 'automation')
    expect(filtered(:automation)).to eq([by_rule])
  end

  it 'leaves the lines with no known author out of "Só pessoas"' do
    line('Automação · Atendimento adicionou a etiqueta vip')
    line("Ana Paula abriu a conversa ao assumir\n#{text('status.open', user_name: 'Ana')}")

    expect(filtered(:people)).to be_empty
    expect(filtered(:automation)).to be_empty
  end

  it 'works in every language, and tells nothing in one without the texts' do
    without, with = I18n.available_locales.partition { |locale| I18n.t('conversations.activity.status.open', locale: locale, default: '').blank? }
    without.each do |locale|
      account.locale = locale
      expect(described_class.new(account).actor('Ana')).to be_nil, locale.to_s
      expect(filtered(:people) + filtered(:automation)).to be_empty
    end
    with.each do |locale|
      account.locale = locale
      content = I18n.t('conversations.activity.status.open', locale: locale, user_name: 'Ana')
      expect(described_class.new(account).actor(content)&.id).to eq(ana.id), locale.to_s
      expect { filtered(:people) }.not_to raise_error
    end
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
