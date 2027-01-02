FactoryBot.define do
  factory :short_link do
    account
    destination_url { 'https://shop.example.com/offer' }
  end
end
