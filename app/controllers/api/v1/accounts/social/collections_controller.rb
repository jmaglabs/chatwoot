# The collections of the "Biblioteca".
class Api::V1::Accounts::Social::CollectionsController < Api::V1::Accounts::BaseController
  include SocialAccess

  before_action :fetch_collection, only: %i[update destroy]

  # Two people saved the same name at the same moment: the index of the table refuses the second.
  rescue_from ActiveRecord::RecordNotUnique do
    render_social_refusal { I18n.t('social.library.errors.collection_taken') }
  end

  def index
    counts = SocialMediaCollectionItem.where(collection_id: collections.select(:id)).group(:collection_id).count
    render json: { payload: collections.by_name.map { |collection| payload(collection, counts.fetch(collection.id, 0)) } }
  end

  def create
    render json: { payload: payload(collections.create!(collection_params), 0) }, status: :created
  end

  def update
    @collection.update!(collection_params)
    render json: { payload: payload(@collection, @collection.items.count) }
  end

  def destroy
    return head :no_content if @collection.destroy

    render json: { error: @collection.errors.map(&:message).join(' ') }, status: :unprocessable_entity
  end

  private

  def collections
    Current.account.social_media_collections
  end

  def fetch_collection
    @collection = collections.find(params[:id])
  end

  def collection_params
    params.permit(:name)
  end

  def payload(collection, files_count)
    { id: collection.id, name: collection.name, files_count: files_count }
  end
end
