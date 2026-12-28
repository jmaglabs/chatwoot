# https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media
class Social::Publishing::InstagramStory < Social::Publishing::Instagram
  def prepare
    return if target.container_id

    people = publication.mentions.map { |username| { username: username } }
    create_container(media_type: 'STORIES', **address, **{ user_tags: people }.compact_blank)
  end

  private

  def address
    file = files.first
    file.image? ? { image_url: media_url(file) } : { video_url: media_url(file) }
  end
end
