class Api::V1::Accounts::WebhooksController < Api::V1::Accounts::BaseController
  # A setting of the company, whatever the system.
  account_system :any
  before_action :check_authorization
  requires_account_module :api_and_webhooks
  before_action :fetch_webhook, only: [:update, :destroy]

  def index
    @webhooks = Current.account.webhooks
  end

  def create
    @webhook = Current.account.webhooks.new(webhook_params)
    @webhook.save!
  end

  def update
    @webhook.update!(webhook_params)
  end

  def destroy
    @webhook.destroy!
    head :ok
  end

  private

  def webhook_params
    params.require(:webhook).permit(:inbox_id, :name, :url, :payload_format, :signing_secret, :remove_signing_secret, subscriptions: [])
  end

  def fetch_webhook
    @webhook = Current.account.webhooks.find(params[:id])
  end
end
