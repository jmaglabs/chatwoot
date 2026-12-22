require 'rails_helper'

# Test times are set straight in the database.
# rubocop:disable Rails/SkipsModelValidations

# Only the test database: no AI call, nothing merged, deleted or moved.
RSpec.describe Crm::AiTeam::Agents::Organizer do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  def answer(user = admin)
    described_class.new(account: account, user: user).answer('Tem contatos duplicados ou cartões parados?', history: [])
  end

  it 'lists repeated contacts, incomplete records and stalled cards, and changes nothing' do
    create(:contact, account: account, name: '[TESTE] Ana Souza', phone_number: '+5521966777001')
    newest = create(:contact, account: account, name: '[TESTE] Ana S.', phone_number: '+552166777001')
    create(:contact, account: account, name: '[TESTE] Bruno Lima', phone_number: '+5521966777002')
    create(:contact, account: account, name: '[TESTE] bruno lima', phone_number: '+5521966777003')
    create(:contact, account: account, name: '[TESTE] Lead Vazio', contact_type: :lead)
    create(:contact, account: account, name: '', phone_number: '+5521966777004')
    funnel = create(:crm_funnel, :with_stages, account: account, name: '[TESTE] Vendas')
    stalled = create(:crm_task, funnel: funnel, title: '[TESTE] Proposta parada')
    stalled.update_columns(stage_entered_at: 20.days.ago)
    create(:crm_task, funnel: funnel, title: '[TESTE] Proposta nova').update_columns(stage_entered_at: 2.days.ago)
    create(:crm_task, funnel: funnel, title: '[TESTE] Ganha', stage: funnel.stages.won.first).update_columns(stage_entered_at: 30.days.ago)

    reply = nil
    expect { reply = answer }.not_to(change { [Contact.count, CrmTask.pluck(:stage_id, :closed_at)] })

    expect(reply.payload[:numbers]).to eq(repeated_phones: 1, repeated_names: 1, leads_without_contact: 1, contacts_without_name: 1,
                                          stalled_cards: 1, stale_days: 14)
    expect(reply.content).to include(I18n.t('crm_ai_team.organizer.safe')).and include(I18n.t('crm_ai_team.organizer.next_step.phones'))
    expect(reply.actions.pluck(:type)).to eq(%w[list list list link schedule])
    expect(reply.actions.first[:items]).to match([
                                                   include(name: '[TESTE] Ana S. · [TESTE] Ana Souza', route: 'contacts_edit',
                                                           params: { contactId: newest.id }),
                                                   include(name: '[TESTE] bruno lima · [TESTE] Bruno Lima')
                                                 ])
    expect(reply.actions.second[:items].pluck(:name)).to contain_exactly('[TESTE] Lead Vazio', I18n.t('crm_ai_team.organizer.no_name'))
    expect(reply.actions.third[:items]).to eq([{ name: '[TESTE] Proposta parada', route: 'crm_funnel', params: { funnelId: funnel.id },
                                                 detail: "[TESTE] Vendas › Novo · #{I18n.t('crm_ai_team.waited.days', count: 20)}" }])
  end

  it 'says there is nothing to tidy' do
    create(:contact, account: account, name: '[TESTE] Carla Dias', phone_number: '+5521966777010')

    reply = answer

    expect(reply.content).to eq(I18n.t('crm_ai_team.organizer.all_good', days: 14))
    expect(reply.actions.pluck(:type)).to eq(%w[link schedule])
  end

  it 'leaves out the cards of funnels the person may not see' do
    funnel = create(:crm_funnel, :with_stages, account: account)
    create(:crm_task, funnel: funnel).update_columns(stage_entered_at: 20.days.ago)
    agent = create(:user, account: account, role: :agent)

    expect(answer(agent).payload[:numbers][:stalled_cards]).to eq(0)

    create(:crm_funnel_member, funnel: funnel, user: agent)
    expect(answer(agent).payload[:numbers][:stalled_cards]).to eq(1)
  end
end
# rubocop:enable Rails/SkipsModelValidations
