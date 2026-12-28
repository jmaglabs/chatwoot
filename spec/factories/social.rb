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

  factory :social_publication do
    account
    request_id { SecureRandom.uuid }
    caption { 'Chegou a coleção nova' }

    transient do
      inboxes { [] }
      media { [] }
    end

    after(:create) do |publication, evaluator|
      evaluator.media.each_with_index { |file, position| publication.publication_files.create!(file: file, position: position) }
      evaluator.inboxes.each { |inbox| publication.targets.create!(inbox: inbox) }
    end
  end
end
