# The photos and videos of the "Biblioteca".
class Api::V1::Accounts::Social::FilesController < Api::V1::Accounts::BaseController
  include SocialAccess

  PER_PAGE = 24
  USES = 50

  before_action :fetch_file, only: %i[update destroy uses]

  def index
    files = found_files.recent_first.includes(:created_by, :collection_items, file_attachment: { blob: :variant_records })
                       .page(params[:page]).per(PER_PAGE)
    render json: {
      payload: files.map { |file| SocialPresenter.file(file) },
      meta: { total: files.total_count, per_page: PER_PAGE, limits: Social::Upload.limits }
    }
  end

  def create
    upload = Social::Upload.new(params[:file], params.permit(:width, :height, :duration_ms))
    return render json: { error: upload.error_text }, status: :unprocessable_entity if upload.error

    file = upload.save(Current.account, Current.user, chosen_collections)
    render json: { payload: SocialPresenter.file(file) }, status: :created
  end

  def update
    @file.transaction do
      @file.update!(params.permit(:name))
      @file.collections = chosen_collections if params.key?(:collection_ids)
    end
    render json: { payload: SocialPresenter.file(@file.reload) }
  end

  def destroy
    return head :no_content if @file.destroy

    render json: { error: @file.errors.full_messages.join(' ') }, status: :unprocessable_entity
  end

  # Where it is or was used, the newest first.
  def uses
    publications = social_publications.where(id: @file.publication_files.select(:publication_id))
                                      .includes(targets: { inbox: { channel: {}, account: :facebook_pages } }).order(id: :desc).limit(USES)
    render json: { payload: publications.map { |publication| SocialPresenter.use(publication) } }
  end

  private

  def files
    Current.account.social_media_files
  end

  def fetch_file
    @file = files.find(params[:id])
  end

  def found_files
    found = files
    found = found.named(params[:q].to_s.strip) if params[:q].present?
    found = found.where(kind: params[:kind]) if params[:kind].present?
    found = found.in_collection(params[:collection_id]) if params[:collection_id].present?
    found
  end

  def chosen_collections
    Current.account.social_media_collections.where(id: Array(params[:collection_ids])).to_a
  end
end
