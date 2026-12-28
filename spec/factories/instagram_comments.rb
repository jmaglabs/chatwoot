FactoryBot.define do
  factory :instagram_post do
    account { inbox.account }
    sequence(:external_id) { |n| "media-#{n}" }
    caption { 'Post de teste' }
    media_type { 'IMAGE' }
    posted_at { 1.day.ago }
  end

  factory :instagram_comment do
    instagram_post
    account { instagram_post.account }
    inbox { instagram_post.inbox }
    sequence(:external_id) { |n| "comment-#{n}" }
    from_external_id { 'person-1' }
    username { 'maria' }
    text { 'Quanto custa?' }
    commented_at { 1.hour.ago }
  end

  factory :instagram_comment_automation do
    account { inbox.account }
    name { 'Quero o link' }
    enabled_at { 1.day.ago }
    all_posts { true }
    match_type { 'any' }
    direct_text { 'Oi, {usuario}! Aqui está.' }
  end
end
