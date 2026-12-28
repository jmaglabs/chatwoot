# Why a file cannot be a story, as keys of social.stories.errors; empty when it can. What the browser could not read (the length or
# the size of a video) is left to the network.
# https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media
# https://developers.facebook.com/docs/page-stories-api
class Social::Stories::Fit
  DURATION = (3_000..60_000)
  FACEBOOK_SIZE = [540, 960].freeze

  # networks: 'instagram' and 'facebook', as in SocialPresenter.network.
  pattr_initialize :file, :networks

  def problems
    return [] if file.image?

    [
      (:video_length if file.duration_ms && !DURATION.cover?(file.duration_ms)),
      (:facebook_video_small if networks.include?('facebook') && small?)
    ].compact
  end

  # Said to the person.
  def texts
    problems.map { |problem| I18n.t("social.stories.errors.#{problem}") }
  end

  private

  def small?
    file.width && file.height && (file.width > file.height || file.width < FACEBOOK_SIZE.first || file.height < FACEBOOK_SIZE.last)
  end
end
