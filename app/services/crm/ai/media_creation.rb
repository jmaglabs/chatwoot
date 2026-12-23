# Imagens e vídeos of the AI agents: an agent that the administrator allowed
# (CrmAiAgent#media_creation, off by default) may create an image, or a video,
# when the customer asks, with the account's OpenRouter key, and send it in the
# conversation. The cost of each one goes to Uso da IA.
#
# OpenRouter APIs used (https://openrouter.ai/docs/guides/overview/multimodal/image-generation,
# https://openrouter.ai/docs/guides/overview/multimodal/video-generation):
# - POST /api/v1/images: one image, inline in base64, with its cost in usage.cost (USD);
# - POST /api/v1/videos: a job that takes from seconds to minutes. GET /api/v1/videos/{id}
#   says pending, in_progress, completed, failed, cancelled or expired, with usage.cost
#   when it is done; GET /api/v1/videos/{id}/content?index=0 gives the MP4;
# - GET /api/v1/images/models and /api/v1/videos/models: the models (Crm::Ai::MediaCreation::Catalog).
module Crm::Ai::MediaCreation
  MODES = %w[off images images_and_videos].freeze
  IMAGE_FEATURE = 'image_creation'.freeze
  VIDEO_FEATURE = 'video_creation'.freeze
  FEATURES = [IMAGE_FEATURE, VIDEO_FEATURE].freeze
  PROVIDER = 'openrouter'.freeze
  BASE_URL = 'https://openrouter.ai/api/v1'.freeze

  # Per answer and per conversation, so a customer cannot run up the bill.
  MAX_IMAGES_PER_ANSWER = 1
  MAX_IMAGES_PER_CONVERSATION = 5
  MAX_VIDEOS_PER_CONVERSATION = 1
  # The shapes the agent may ask for; each model says which ones it takes.
  SHAPES = { 'square' => '1:1', 'landscape' => '16:9', 'portrait' => '9:16' }.freeze
  MAX_PROMPT = 1_000
  # What WhatsApp takes (Crm::Chatbots::Media), so the same file goes to every inbox.
  IMAGE_TYPES = %w[image/jpeg image/png].freeze
  MAX_IMAGE_BYTES = 5.megabytes
  MAX_VIDEO_BYTES = 16.megabytes
  # Reserved in the monthly budget before a call, in US dollar cents, when the
  # price is not known beforehand. The row gets the real cost after.
  IMAGE_ESTIMATE_CENTS = 20
  VIDEO_ESTIMATE_SECONDS = 10
  VIDEO_FALLBACK_ESTIMATE_CENTS = 500
  # Polling of a video (the docs say every 10 to 30 seconds), for at most VIDEO_POLLS times.
  VIDEO_POLL_INTERVAL = 30.seconds
  VIDEO_POLLS = 40
  VIDEO_DONE = 'completed'.freeze
  VIDEO_WAITING = %w[pending in_progress].freeze
  JOB_ID_FORMAT = /\A[A-Za-z0-9_-]{1,120}\z/

  def self.mode_includes?(mode, kind)
    case kind
    when :image then %w[images images_and_videos].include?(mode.to_s)
    when :video then mode.to_s == 'images_and_videos'
    else false
    end
  end

  # The account's OpenRouter key, only while it is turned on.
  def self.key_for(account)
    Crm::Ai::AccountProvider.key_for(account, PROVIDER)
  end

  # US dollars as cents with 6 decimals, as every CrmAiUsage row.
  def self.cents(usd)
    value = BigDecimal(usd.to_s)
    value.negative? ? 0 : (value * 100).round(6)
  rescue ArgumentError, TypeError
    nil
  end
end
