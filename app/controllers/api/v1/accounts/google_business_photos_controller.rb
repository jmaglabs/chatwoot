# The photos the business put in a profile, read on Google every time. Administrators only.
#
# GET    .../google_business_profiles/:google_business_profile_id/photos { page_token: } -> { payload:, meta: { total:, next_page_token: } }
# POST   .../photos { file_id: of the "Biblioteca", category: } -> 204. Google may look at it before showing it
# DELETE .../photos/:id -> 204
class Api::V1::Accounts::GoogleBusinessPhotosController < Api::V1::Accounts::BaseController
  include GoogleBusinessProfileCall

  PER_PAGE = 24
  # Without dots: '..' would leave the photos, and point to the profile itself.
  PHOTO_ID = /\A[\w=-]+\z/

  def index
    page = google.photos(@google_profile.google_path, page_size: PER_PAGE, page_token: params[:page_token].presence)
    photos = Array(page['mediaItems']).grep(Hash).map { |media| GoogleBusinessPhotoPresenter.new(media).payload }
    render json: { payload: photos, meta: { total: page['totalMediaItemCount'], next_page_token: page['nextPageToken'].presence } }
  end

  def create
    file = Current.account.social_media_files.find(params[:file_id])
    photo = GoogleBusiness::PhotoUpload.new(file, params[:category]).payload
    change_on_google('photos', unconfirmed: :photo_unconfirmed) { google.add_photo(@google_profile.google_path, **photo) }
    head :no_content
  end

  def destroy
    raise GoogleBusiness::Error, :photo_gone unless PHOTO_ID.match?(params[:id])

    name = "#{@google_profile.google_path}/media/#{ERB::Util.url_encode(params[:id])}"
    change_on_google('photos', unconfirmed: :photo_unconfirmed) { google.delete_photo(name) }
    head :no_content
  end
end
