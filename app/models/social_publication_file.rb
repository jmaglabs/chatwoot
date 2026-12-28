# A photo or a video of a post, in its place in the carousel.
class SocialPublicationFile < ApplicationRecord
  belongs_to :publication, class_name: 'SocialPublication', inverse_of: :publication_files
  belongs_to :file, class_name: 'SocialMediaFile', inverse_of: :publication_files
end
