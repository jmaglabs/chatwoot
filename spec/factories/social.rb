FactoryBot.define do
  factory :social_media_file do
    account
    sequence(:name) { |n| "foto-#{n}.png" }
    kind { 'image' }
    byte_size { 100 }
    file { Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png') }
  end

  factory :social_media_collection do
    account
    sequence(:name) { |n| "Coleção #{n}" }
  end
end
