# Imagens e vídeos, in the Configuração of a CrmAiAgent (Crm::Ai::MediaCreation):
# media_creation 'off' (default), 'images' or 'images_and_videos', with the
# OpenRouter model of each. A missing key never blocks saving: the agent just
# does not get the tools until the key is there.
module CrmAiAgentMediaCreation
  extend ActiveSupport::Concern

  included do
    validates :media_creation, inclusion: { in: Crm::Ai::MediaCreation::MODES, message: ->(*) { error_text(:media_creation_invalid) } },
                               if: :media_creation_column?
    validates :image_model, presence: { message: ->(*) { error_text(:image_model_blank) } },
                            if: -> { media_creation_column? && Crm::Ai::MediaCreation.mode_includes?(media_creation, :image) }
    validates :video_model, presence: { message: ->(*) { error_text(:video_model_blank) } },
                            if: -> { media_creation_column? && Crm::Ai::MediaCreation.mode_includes?(media_creation, :video) }
    validates :image_model, :video_model, format: { with: Crm::Ai::AccountProvider::OPENROUTER_MODEL_FORMAT,
                                                    message: ->(*) { error_text(:media_model_invalid) } },
                                          allow_nil: true, if: :media_creation_column?

    before_validation :normalize_media_creation, if: :media_creation_column?
  end

  def creates_media?
    media_creation_column? && media_creation != 'off'
  end

  private

  # Older data migrations save this model before the column exists.
  def media_creation_column?
    has_attribute?(:media_creation)
  end

  def normalize_media_creation
    self.media_creation = media_creation.to_s.strip.downcase.presence || 'off'
    self.image_model = image_model.to_s.strip.presence
    self.video_model = video_model.to_s.strip.presence
  end
end
