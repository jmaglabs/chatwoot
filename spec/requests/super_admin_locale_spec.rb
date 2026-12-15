require 'rails_helper'

RSpec.describe 'Super Admin localization', type: :request do
  it 'localizes the common account actions using the installation locale' do
    sign_in(create(:super_admin), scope: :super_admin)
    create(:account)

    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get super_admin_accounts_path }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Criar conta', 'Buscar contas', 'Editar', 'Excluir', 'Tem certeza?')
  end
end
