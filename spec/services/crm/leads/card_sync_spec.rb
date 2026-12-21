require 'rails_helper'

RSpec.describe Crm::Leads::CardSync do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:contact) { create(:contact, account: account) }
  let!(:mark) { create(:crm_lead_mark, account: account, contact: contact) }
  let(:card) { create(:crm_task, funnel: funnel, contact: contact) }

  after { Current.reset }

  # Moves the card as the API does and hands the real events to the listener.
  def move(task, kind, funnel: self.funnel)
    events = []
    allow(Rails.configuration.dispatcher).to receive(:dispatch) { |*args| events << args }
    Current.user = admin
    task.place!(funnel.stages.find_by!(kind: kind))
    events.select { |args| args.first == Events::Types::CRM_TASK_UPDATED }
          .each { |args| CrmLeadListener.instance.crm_task_updated(Events::Base.new(args.first, args.second, args.last)) }
    mark.reload
  end

  it 'makes the lead a customer, with the card, who moved it and when' do
    mark.change_status!('qualified')

    expect(move(card, :won)).to have_attributes(status: 'customer', status_task_id: card.id, status_changed_by_id: admin.id)
    expect(mark.status_changed_at).to be_within(1.minute).of(Time.current)
  end

  it 'gives the lead back as it was when the card leaves the won stage' do
    mark.change_status!('lost', lost_reason: 'price')
    move(card, :won)

    expect(move(card, :open)).to have_attributes(status: 'lost', lost_reason: 'price', status_task_id: nil)
  end

  it 'keeps a customer marked by hand, whatever the card does' do
    mark.change_status!('customer', user: admin)
    move(card, :won)

    expect(move(card, :open).status).to eq('customer')
  end

  it 'keeps the customer while another card is won' do
    other_funnel = create(:crm_funnel, :with_stages, account: account)
    other = create(:crm_task, funnel: other_funnel, contact: contact)
    move(card, :won)
    move(other, :won, funnel: other_funnel)

    expect(move(card, :open)).to have_attributes(status: 'customer', status_task_id: other.id)
    expect(move(other, :open, funnel: other_funnel).status).to eq('new')
  end

  it 'does not repeat itself' do
    move(card, :won)
    expect { 2.times { described_class.new(card.reload).perform } }.not_to change(CrmLeadChange, :count)
  end

  it 'loses the lead only when no other card is open, and opens it again with the card' do
    other = create(:crm_task, funnel: funnel, contact: contact)
    expect(move(card, :lost).status).to eq('new')

    expect(move(other, :lost)).to have_attributes(status: 'lost', lost_reason: 'other', lost_reason_text: 'Perdido', status_task_id: other.id)
    expect(move(other, :open)).to have_attributes(status: 'new', lost_reason: nil)
  end

  it 'uses the meaning of the lost stage as the reason' do
    funnel.stages.lost.first.update!(meaning: 'no_response')

    expect(move(card, :lost)).to have_attributes(status: 'lost', lost_reason: 'no_answer', lost_reason_text: nil)
  end

  it 'follows the card to another contact' do
    move(card, :won)
    other_mark = create(:crm_lead_mark, account: account)
    card.update!(contact: other_mark.contact)
    described_class.new(card).perform

    expect([mark.reload.status, other_mark.reload.status]).to eq(%w[new customer])
  end

  it 'does nothing without the module or for a contact that is not a lead' do
    account.disable_features!('crm_leads')
    expect(move(card, :won).status).to eq('new')
    account.enable_features!('crm_leads')
    CrmLeadMark.unmark!(contact, admin)
    described_class.new(card.reload).perform

    expect(mark.reload).to have_attributes(status: 'new', active: false)
  end

  it 'sends no conversion to Meta' do
    expect { move(card, :won) }.not_to change(CrmConversionEvent, :count)
  end
end
