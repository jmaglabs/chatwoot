# The Meta dataset of each WhatsApp inbox of the account. Administrators only.
#
# PATCH crm/meta_connection/inboxes/:inbox_id { meta_dataset: { dataset_id, page_id, enabled } }
# POST  crm/meta_connection/inboxes/:inbox_id/link_dataset -> asks Meta for the
#       dataset of the inbox's WhatsApp Business Account (creates one if needed)
class Api::V1::Accounts::Crm::MetaDatasetsController < Api::V1::Accounts::BaseController
  before_action :fetch_connection
  before_action :fetch_dataset

  def update
    @dataset.assign_attributes(dataset_params)
    return render_errors unless @dataset.save

    render 'api/v1/accounts/crm/meta_connections/show'
  end

  def link_dataset
    outcome = MetaCapi::DatasetLinker.new(connection: @connection, dataset: @dataset).perform
    return render json: { message: outcome.message }, status: :unprocessable_entity unless outcome.ok

    render 'api/v1/accounts/crm/meta_connections/show'
  end

  private

  def fetch_connection
    @connection = CrmMetaConnection.for(Current.account)
    authorize @connection, :update?
  end

  def fetch_dataset
    inbox = Current.account.inboxes.find(params[:inbox_id])
    @dataset = CrmMetaDataset.find_or_initialize_by(account_id: Current.account.id, inbox: inbox)
  end

  def dataset_params
    params.require(:meta_dataset).permit(:dataset_id, :page_id, :enabled)
  end

  def render_errors
    render json: { message: @dataset.errors.map(&:message).uniq.join(' '), attributes: @dataset.errors.attribute_names },
           status: :unprocessable_entity
  end
end
