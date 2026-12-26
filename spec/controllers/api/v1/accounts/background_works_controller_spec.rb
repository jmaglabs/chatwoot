require 'rails_helper'

RSpec.describe 'Background works API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def answer(user)
    get "/api/v1/accounts/#{account.id}/background_works", headers: user.create_new_auth_token
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def run(kind, **attributes)
    create(:crm_ai_background_run, account: account, kind: kind, finished_at: nil, status: 'running', **attributes)
  end

  it 'shows how far the readings and analyses of the AI got' do
    learning = run('self_learning', items_processed: 673, details: { 'on_demand' => 1, 'requested' => 2922, 'only' => 'learn' })
    pending = run('pending_analysis', items_processed: 5, started_at: 1.hour.ago, details: { 'total' => 8, 'analysed' => 2, 'failed' => 3 })
    create(:crm_ai_background_run, status: 'running', finished_at: nil)

    body = answer(admin)

    expect(body['available']).to be(true)
    expect(body['items']).to eq(
      [{ 'key' => "ai-#{learning.id}", 'type' => 'ai', 'kind' => 'self_learning', 'state' => 'running', 'only' => 'learn',
         'done' => 673, 'total' => 2922, 'failed' => 0 },
       { 'key' => "ai-#{pending.id}", 'type' => 'ai', 'kind' => 'pending_analysis', 'state' => 'running', 'only' => nil,
         'done' => 5, 'total' => 8, 'failed' => 3 }]
    )
  end

  it 'shows the daily round while it runs, with no total' do
    daily = run('daily_audit', items_processed: 40, details: { 'daily' => 1 })
    create(:crm_ai_background_run, account: account, kind: 'daily_audit', details: { 'daily' => 1 })

    expect(answer(admin)['items']).to contain_exactly(include('key' => "ai-#{daily.id}", 'done' => 40, 'total' => nil))
  end

  it 'keeps for a day the last work a person asked for, with how it ended' do
    create(:crm_ai_background_run, account: account, kind: 'pending_analysis', started_at: 2.hours.ago, details: { 'total' => 9, 'analysed' => 9 })
    done = create(:crm_ai_background_run, account: account, kind: 'pending_analysis', items_processed: 8,
                                          details: { 'total' => 8, 'analysed' => 5, 'failed' => 3 })
    stopped = create(:crm_ai_background_run, account: account, started_at: 3.hours.ago, items_processed: 50,
                                             details: { 'on_demand' => 1, 'requested' => 90, 'stopped_cost_cap' => 1 })
    create(:crm_ai_background_run, account: account, details: { 'daily' => 1 })
    create(:crm_ai_background_run, account: account, kind: 'audit_on_demand', started_at: 2.days.ago, updated_at: 2.days.ago)

    expect(answer(admin)['items']).to contain_exactly(
      include('key' => "ai-#{done.id}", 'state' => 'done', 'done' => 5, 'total' => 8, 'failed' => 3),
      include('key' => "ai-#{stopped.id}", 'state' => 'stopped', 'done' => 50, 'total' => 90)
    )
  end

  it 'does not show the one that ended while another of the same kind runs' do
    create(:crm_ai_background_run, account: account, kind: 'pending_analysis', details: { 'total' => 8, 'analysed' => 8 })
    running = run('pending_analysis', details: { 'total' => 3 })

    expect(answer(admin)['items'].pluck('key')).to eq(["ai-#{running.id}"])
  end

  it 'tells a cancelled work, one blocked by the limit and one cut short' do
    create(:crm_ai_background_run, account: account, kind: 'pending_analysis', details: { 'total' => 8, 'analysed' => 2, 'cancelled' => 1 })
    run('self_learning', started_at: 9.hours.ago, updated_at: 7.hours.ago, details: { 'on_demand' => 1, 'requested' => 90 })
    create(:crm_ai_background_run, account: account, kind: 'audit_on_demand', status: 'skipped', skip_reason: 'blocked_budget', items_processed: 0)

    expect(answer(admin)['items'].to_h { |item| item.values_at('kind', 'state') })
      .to eq('pending_analysis' => 'cancelled', 'self_learning' => 'stopped', 'audit_on_demand' => 'stopped')
  end

  it 'shows the imports and exports going on, not the ended or stalled ones' do
    account.enable_features!('data_import')
    import = create(:data_import, :intercom, account: account, name: 'Importação de teste', status: :processing,
                                             stats: { 'contacts' => { 'imported' => 10, 'total' => 40 },
                                                      'conversations' => { 'processed' => 5, 'imported' => 4, 'total' => 60 } })
    create(:data_import, :intercom, account: account, status: :completed)
    create(:data_import, :intercom, account: account, status: :processing, updated_at: 1.hour.ago)
    export = create_export(status: :processing, processed_records: 7, total_records: 20)
    create_export(status: :completed)

    expect(answer(admin)['items']).to eq(
      [{ 'key' => "import-#{import.id}", 'type' => 'import', 'id' => import.id, 'name' => 'Importação de teste', 'state' => 'running',
         'done' => 15, 'total' => 100 },
       { 'key' => "export-#{export.id}", 'type' => 'export', 'id' => export.id, 'name' => 'Exportação de teste', 'state' => 'running',
         'done' => 7, 'total' => 20 }]
    )
  end

  it 'has no total while the import does not know the total of one of its types' do
    account.enable_features!('data_import')
    create(:data_import, :intercom, account: account, status: :processing,
                                    stats: { 'contacts' => { 'imported' => 10, 'total' => 40 }, 'conversations' => { 'imported' => 0 } })

    expect(answer(admin)['items']).to contain_exactly(include('done' => 10, 'total' => nil))
  end

  it 'shows nothing of it to a person without permission, who need not ask again' do
    run('pending_analysis', details: { 'total' => 8 })
    create_export(status: :processing)

    expect(answer(agent)).to eq('available' => false, 'items' => [])
  end

  it 'does not show the AI while its module is off' do
    run('pending_analysis', details: { 'total' => 8 })
    allow(AccountModules).to receive(:enabled?).and_call_original
    allow(AccountModules).to receive(:enabled?).with(account, 'ai_agents').and_return(false)

    expect(answer(admin)['items']).to eq([])
  end

  it 'is only for people of the account' do
    [create(:user, account: create(:account), role: :administrator).create_new_auth_token, {}].each do |headers|
      get "/api/v1/accounts/#{account.id}/background_works", headers: headers
      expect(response).to have_http_status(:unauthorized)
    end
  end

  def create_export(**attributes)
    account.data_exports.create!(name: 'Exportação de teste', data_type: 'contacts', export_options: { 'columns' => ['name'] }, **attributes)
  end
end
