require 'rails_helper'

RSpec.describe Crm::AiTeam::Qualifier::Templates do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:admin) { create(:user, account: account, role: :administrator).account_users.find_by(account: account) }
  let(:agent) { create(:user, account: account, role: :agent).account_users.find_by(account: account) }

  def template(name, body, status: 'APPROVED', category: 'MARKETING', **parts)
    buttons, header, footer = parts.values_at(:buttons, :header, :footer)
    components = [{ 'type' => 'BODY', 'text' => body }]
    components << header if header
    components << { 'type' => 'FOOTER', 'text' => footer } if footer
    components << { 'type' => 'BUTTONS', 'buttons' => buttons } if buttons
    { 'name' => name, 'language' => 'pt_BR', 'status' => status, 'category' => category, 'components' => components }
  end

  def stop_button
    [{ 'type' => 'QUICK_REPLY', 'text' => 'Não quero receber' }]
  end

  before do
    channel.update_columns(message_templates: [ # rubocop:disable Rails/SkipsModelValidations
                             template('com_botao', 'Olá {{1}}! Vimos sua empresa no Google.', buttons: stop_button),
                             template('com_rodape', 'Olá! Podemos ajudar?', footer: 'Responda SAIR para não receber mais.'),
                             template('sem_saida', 'Olá! Não pare de sorrir.'),
                             template('pendente', 'Oi {{1}}', status: 'PENDING', buttons: stop_button),
                             template('codigo', 'Seu código é {{1}}', category: 'AUTHENTICATION', buttons: stop_button),
                             template('dois_valores', 'Oi {{1}}, {{2}}', buttons: stop_button),
                             template('com_imagem', 'Oi', buttons: stop_button, header: { 'type' => 'HEADER', 'format' => 'IMAGE' })
                           ])
  end

  it 'keeps only approved templates with a way out and at most the name of the lead to fill' do
    usable = described_class.usable(account, admin)

    expect(usable.pluck('name')).to eq(%w[com_botao com_rodape])
    expect(usable.first).to include('inbox_id' => channel.inbox.id, 'language' => 'pt_BR', 'variable' => '1', 'category' => 'MARKETING')
  end

  it 'gives someone who is not an administrator only the templates of their inboxes' do
    expect(described_class.usable(account, agent)).to eq([])
    expect(described_class.current(account, agent, channel.inbox.id, 'com_botao', 'pt_BR')).to be_nil
    expect(described_class.usable(account, nil)).to eq([])

    create(:inbox_member, user: agent.user, inbox: channel.inbox)

    expect(described_class.usable(account, agent).pluck('name')).to eq(%w[com_botao com_rodape])
    expect(described_class.current(account, agent, channel.inbox.id, 'com_botao', 'pt_BR')).to include('name' => 'com_botao')
  end

  it 'leaves out the inboxes without Meta templates' do
    channel.update_columns(provider: 'waha') # rubocop:disable Rails/SkipsModelValidations

    expect(described_class.usable(account, admin)).to eq([])
  end

  it 'fills the name of the lead in the text and in what WhatsApp gets' do
    usable = described_class.usable(account, admin).first

    expect(described_class.text_for(usable, 'Clínica Sorriso')).to eq('Olá Clínica Sorriso! Vimos sua empresa no Google.')
    expect(described_class.params_for(usable, 'Clínica Sorriso'))
      .to eq('name' => 'com_botao', 'language' => 'pt_BR', 'category' => 'MARKETING', 'content_mode' => 'raw_template',
             'processed_params' => { 'body' => { '1' => 'Clínica Sorriso' } })
    expect(Whatsapp::TemplateCompleteness.complete?(channel, described_class.params_for(usable, 'Ana'))).to be(true)
  end

  it 'picks the template named in the request' do
    usable = described_class.usable(account, admin)

    expect(described_class.pick(usable, 'Enviar o modelo com_rodape')['name']).to eq('com_rodape')
    expect(described_class.pick(usable, 'Primeiro contato')['name']).to eq('com_botao')
  end
end
