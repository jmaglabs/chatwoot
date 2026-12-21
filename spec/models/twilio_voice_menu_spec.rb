require 'rails_helper'

RSpec.describe TwilioVoiceMenu do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  def build_menu(**attrs)
    build(:twilio_voice_menu, account: account, **attrs)
  end

  def codes(menu)
    menu.validate
    menu.errors.map { |error| "#{error.attribute}.#{error.options[:message] || error.type}" }
  end

  it 'normalizes the options, sorted by key, and the fallback' do
    menu = create(:twilio_voice_menu, account: account, name: '  Principal  ',
                                      options: [{ digit: '2', label: ' Suporte ', action: 'inbox', target_id: 9, message: 'x' },
                                                { digit: '1', label: 'Fim', action: 'message', message: ' Até  logo ' }])

    expect(menu.name).to eq('Principal')
    expect(menu.options).to eq([{ 'digit' => '1', 'label' => 'Fim', 'action' => 'message', 'target_id' => nil, 'message' => 'Até logo' },
                                { 'digit' => '2', 'label' => 'Suporte', 'action' => 'inbox', 'target_id' => nil, 'message' => '' }])
    expect(menu.fallback).to eq('action' => 'inbox', 'target_id' => nil, 'message' => '')
  end

  it 'refuses wrong keys, repeated keys, empty labels and unknown actions' do
    menu = build_menu(options: [{ digit: '#', label: 'A', action: 'inbox' }, { digit: '1', label: '', action: 'inbox' },
                                { digit: '1', label: 'B', action: 'dial' }])

    expect(codes(menu)).to include('options.invalid_digit', 'options.repeated_digit', 'options.blank_label', 'options.invalid_action')
  end

  it 'needs a name unique in the account, a greeting and at least one option' do
    create(:twilio_voice_menu, account: account, name: 'Principal')

    expect(codes(build_menu(name: 'principal', greeting: '', options: []))).to include('name.taken', 'greeting.blank', 'options.blank')
    expect(build(:twilio_voice_menu, account: other_account, name: 'Principal')).to be_valid
  end

  it 'only points to teams, people and menus of its own account' do
    foreign_team = create(:team, account: other_account)
    foreign_user = create(:user, account: other_account)
    foreign_menu = create(:twilio_voice_menu, account: other_account)
    menu = build_menu(options: [{ digit: '1', label: 'A', action: 'team', target_id: foreign_team.id },
                                { digit: '2', label: 'B', action: 'agent', target_id: foreign_user.id },
                                { digit: '3', label: 'C', action: 'menu', target_id: foreign_menu.id }],
                      fallback: { action: 'repeat' })

    expect(codes(menu)).to include('options.invalid_team', 'options.invalid_agent', 'options.invalid_menu', 'fallback.invalid_action')
  end

  it 'needs the message of a message key' do
    expect(codes(build_menu(options: [{ digit: '1', label: 'A', action: 'message', message: ' ' }]))).to include('options.blank_message')
  end

  it 'duplicates with a free name' do
    menu = create(:twilio_voice_menu, account: account, name: 'Principal')

    expect(menu.duplicate!('(cópia)').name).to eq('Principal (cópia)')
    expect(menu.duplicate!('(cópia)').name).to eq('Principal (cópia) 2')
    expect(account.twilio_voice_menus.count).to eq(3)
  end

  it 'releases the inboxes when deleted, so they never point to nothing' do
    main = create(:twilio_voice_menu, account: account)
    night = create(:twilio_voice_menu, account: account)
    first = create(:channel_twilio_voice, account: account)
    second = create(:channel_twilio_voice, account: account)
    first.update!(menu_settings: { menu_id: main.id, after_hours: 'menu', after_hours_menu_id: night.id })
    second.update!(menu_settings: { menu_id: night.id })

    expect(night.inboxes).to contain_exactly(first.inbox, second.inbox)
    night.destroy!

    expect(first.reload.menu.to_h).to include('menu_id' => main.id, 'after_hours' => 'same', 'after_hours_menu_id' => nil)
    expect(second.reload.menu.enabled?).to be(false)
    expect(first).to be_valid
  end
end
