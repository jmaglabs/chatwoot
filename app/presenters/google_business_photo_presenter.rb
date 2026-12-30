# A photo or a video that the business put in its profile, as Google gives it.
class GoogleBusinessPhotoPresenter
  pattr_initialize :media

  def payload
    {
      # accounts/1/locations/2/media/3
      id: media['name'].to_s.split('/').last, url: web(media['googleUrl']), thumbnail_url: web(media['thumbnailUrl']) || web(media['googleUrl']),
      video: media['mediaFormat'] == 'VIDEO', category: category, created_at: created_at, views: media.dig('insights', 'viewCount')&.to_i
    }
  end

  private

  def category
    name = media.dig('locationAssociation', 'category').to_s.downcase
    name == 'logo' ? 'profile' : name.presence_in(GoogleBusiness::PhotoUpload::CATEGORIES)
  end

  # Google gives 1970 for the photo of the profile.
  def created_at
    time = Time.zone.parse(media['createTime'].to_s)
    time.to_i if time && time.year > 1970
  rescue ArgumentError
    nil
  end

  def web(address)
    address if Social::PublicationRules.web_address?(address)
  end
end
