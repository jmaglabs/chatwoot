require 'rails_helper'

RSpec.describe 'CRM funnel tasks API', type: :request do
  include_context 'with crm funnel users'

  let(:tasks_path) { "#{crm_path}/funnels/#{funnel.id}/tasks" }
  let(:first_stage) { funnel.stages.first }
  let(:second_stage) { funnel.stages.second }

  def add_task(stage, **attributes)
    create(:crm_task, funnel: funnel, stage: stage, **attributes).place!(stage, 0)
  end

  describe 'GET tasks' do
    let(:conversation) { create(:conversation, account: account) }
    let!(:linked) { add_task(first_stage, title: 'Proposta', conversation: conversation, priority: 'high', assignee: member) }
    let!(:loose) { add_task(second_stage, title: 'Revisar contrato') }

    before { conversation.contact.update!(name: 'Joana Prado', email: 'joana@example.com') }

    it 'returns the first page of every column for members' do
      get tasks_path, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['payload'].pluck('id')).to contain_exactly(linked.id, loose.id)
      expect(body['meta']['stage_counts']).to eq(first_stage.id.to_s => 1, second_stage.id.to_s => 1)
      card = body['payload'].find { |item| item['id'] == linked.id }
      expect(card['contact']).to include('name' => 'Joana Prado')
      expect(card['conversation']).to include('display_id' => conversation.display_id, 'inbox_id' => conversation.inbox_id)
      expect(card['assignee']).to include('id' => member.id)
    end

    it 'filters by text, assignee, priority and mine' do
      headers = member.create_new_auth_token
      {
        { q: 'joana@' } => [linked.id], { q: 'prado' } => [linked.id], { q: 'contrato' } => [loose.id],
        { assignee_id: 'none' } => [loose.id], { assignee_id: member.id } => [linked.id],
        { priority: 'high' } => [linked.id], { priority: 'none' } => [loose.id], { mine: true } => [linked.id]
      }.each do |filters, expected|
        get tasks_path, params: filters, headers: headers

        expect(response.parsed_body['payload'].pluck('id')).to eq(expected), "filter #{filters.inspect}"
      end
    end

    it 'pages one column' do
      stub_const('CrmTask::PER_PAGE', 2)
      extra = [add_task(first_stage, title: 'B'), add_task(first_stage, title: 'C')]

      get tasks_path, params: { stage_id: first_stage.id, page: 2 }, headers: member.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to eq([linked.id])
      expect(response.parsed_body['meta']).to include('page' => 2, 'per_page' => 2, 'stage_counts' => { first_stage.id.to_s => 3 })

      get tasks_path, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(*extra.map(&:id), loose.id)
    end

    it 'is hidden from non-members, other accounts and anonymous users' do
      get tasks_path, headers: outsider.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      get tasks_path, headers: other_admin.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      get tasks_path
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST tasks' do
    it 'creates a card at the top of the column' do
      existing = add_task(first_stage)
      due_at = 2.days.from_now.change(usec: 0)

      post tasks_path, params: { title: 'Ligar para cliente', stage_id: first_stage.id, priority: 'urgent', due_at: due_at.iso8601,
                                 assignee_id: member.id, description: 'Confirmar proposta' },
                       headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      task = CrmTask.find(response.parsed_body['id'])
      expect(task).to have_attributes(title: 'Ligar para cliente', priority: 'urgent', due_at: due_at, assignee: member,
                                      created_by: member, position: 0)
      expect(existing.reload.position).to eq(1)
      expect(response.parsed_body['stage_changes'].first['to_stage']['id']).to eq(first_stage.id)
    end

    it 'links a conversation the user can see' do
      conversation = create(:conversation, account: account)
      create(:inbox_member, user: member, inbox: conversation.inbox)

      post tasks_path, params: { title: 'Pedido', stage_id: first_stage.id, conversation_display_id: conversation.display_id },
                       headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      expect(CrmTask.last).to have_attributes(conversation: conversation, contact: conversation.contact)
    end

    it 'does not link conversations the user cannot see' do
      conversation = create(:conversation, account: account)

      post tasks_path, params: { title: 'Pedido', stage_id: first_stage.id, conversation_display_id: conversation.display_id },
                       headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.conversation_not_found'))
    end

    it 'explains invalid values' do
      headers = member.create_new_auth_token

      post tasks_path, params: { title: '', stage_id: first_stage.id }, headers: headers, as: :json
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.title_blank'))

      post tasks_path, params: { title: 'X', stage_id: first_stage.id, priority: 'later' }, headers: headers, as: :json
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.invalid_priority'))

      post tasks_path, params: { title: 'X', stage_id: first_stage.id, due_at: 'amanhã' }, headers: headers, as: :json
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.invalid_due_at'))

      post tasks_path, params: { title: 'X', stage_id: first_stage.id, assignee_id: outsider.id }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.assignee_not_allowed'))

      post tasks_path, params: { title: 'X' }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(CrmTask.count).to eq(0)
    end

    it 'rejects a stage from another funnel' do
      other_stage = create(:crm_funnel_stage, funnel: create(:crm_funnel, account: account))

      post tasks_path, params: { title: 'X', stage_id: other_stage.id }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'is not allowed for non-members, other accounts and anonymous users' do
      post tasks_path, params: { title: 'X', stage_id: first_stage.id }, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      post tasks_path, params: { title: 'X', stage_id: first_stage.id }, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post tasks_path, params: { title: 'X', stage_id: first_stage.id }, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(CrmTask.count).to eq(0)
    end
  end

  describe 'GET tasks/:id' do
    it 'shows the card with its stage history' do
      task = add_task(first_stage)
      task.place!(second_stage, 0)

      get "#{tasks_path}/#{task.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      history = response.parsed_body['stage_changes']
      expect(history.map { |change| [change.dig('from_stage', 'id'), change.dig('to_stage', 'id')] })
        .to eq([[nil, first_stage.id], [first_stage.id, second_stage.id]])
    end

    it 'is hidden from non-members' do
      task = add_task(first_stage)

      get "#{tasks_path}/#{task.id}", headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'PATCH tasks/:id' do
    let!(:task) { add_task(first_stage, priority: 'low', assignee: member) }

    it 'updates the card and clears optional fields' do
      patch "#{tasks_path}/#{task.id}", params: { title: 'Novo título', priority: 'none', assignee_id: nil, due_at: nil },
                                        headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(task.reload).to have_attributes(title: 'Novo título', priority: nil, assignee_id: nil, due_at: nil)
    end

    it 'saves, shows and clears the card value (Valor, R$)' do
      headers = member.create_new_auth_token

      patch "#{tasks_path}/#{task.id}", params: { value_cents: 1_250_050 }, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('value_cents' => 1_250_050, 'currency' => 'BRL')

      patch "#{tasks_path}/#{task.id}", params: { value_cents: '' }, headers: headers, as: :json
      expect(task.reload.value_cents).to be_nil
    end

    it 'refuses a negative or broken value' do
      headers = member.create_new_auth_token

      [-1, '12,50', 1.5, CrmTask::MAX_VALUE_CENTS + 1].each do |value|
        patch "#{tasks_path}/#{task.id}", params: { value_cents: value }, headers: headers, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.invalid_value'))
      end
      expect(task.reload.value_cents).to be_nil
    end

    it 'moves the card to the top of another stage and records who moved it' do
      add_task(second_stage)

      patch "#{tasks_path}/#{task.id}", params: { stage_id: second_stage.id }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(task.reload).to have_attributes(stage_id: second_stage.id, position: 0)
      expect(task.stage_changes.last.user).to eq(member)
    end

    it 'is not allowed for non-members' do
      patch "#{tasks_path}/#{task.id}", params: { title: 'X' }, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(task.reload.title).not_to eq('X')
    end
  end

  describe 'POST tasks/:id/move' do
    it 'moves the card to a position in another stage' do
      task = add_task(first_stage)
      others = [add_task(second_stage, title: 'B'), add_task(second_stage, title: 'A')]

      post "#{tasks_path}/#{task.id}/move", params: { stage_id: second_stage.id, position: 1 }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('stage_id' => second_stage.id, 'position' => 1)
      expect(CrmTask.where(stage: second_stage).ordered.pluck(:id)).to eq([others.last.id, task.id, others.first.id])
    end

    it 'closes the card when it enters the won stage' do
      task = add_task(first_stage)

      post "#{tasks_path}/#{task.id}/move", params: { stage_id: funnel.won_stage.id, position: 0 }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['closed_at']).to be_present
    end

    it 'is not allowed for non-members and anonymous users' do
      task = add_task(first_stage)

      post "#{tasks_path}/#{task.id}/move", params: { stage_id: second_stage.id }, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      post "#{tasks_path}/#{task.id}/move", params: { stage_id: second_stage.id }, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(task.reload.stage).to eq(first_stage)
    end
  end

  describe 'DELETE tasks/:id' do
    it 'deletes the card for members' do
      task = add_task(first_stage)
      remaining = add_task(first_stage)

      delete "#{tasks_path}/#{task.id}", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmTask.exists?(task.id)).to be(false)
      expect(remaining.reload.position).to eq(0)
    end

    it 'is not allowed for non-members, other accounts and anonymous users' do
      task = add_task(first_stage)

      delete "#{tasks_path}/#{task.id}", headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      delete "#{tasks_path}/#{task.id}", headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      delete "#{tasks_path}/#{task.id}", as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(CrmTask.exists?(task.id)).to be(true)
    end
  end
end
