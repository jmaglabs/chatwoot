# Deletes one contact with its conversations, messages and notes. Who is online now
# is kept: the site chat would break in the middle of the conversation.
class Contacts::DestroyService
  class ContactOnline < StandardError; end

  def initialize(contact)
    @contact = contact
  end

  def perform
    raise ContactOnline if @contact.online_presence?

    @contact.destroy!
  end
end
