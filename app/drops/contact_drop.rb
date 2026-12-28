class ContactDrop < BaseDrop
  def name
    names.map(&:capitalize).join(' ')
  end

  def email
    @obj.try(:email)
  end

  def phone_number
    @obj.try(:phone_number)
  end

  def first_name
    names.first&.capitalize
  end

  def last_name
    names.last.capitalize if names.size > 1
  end

  def custom_attribute
    custom_attributes = @obj.try(:custom_attributes) || {}
    custom_attributes.transform_keys(&:to_s)
  end

  private

  def names
    @obj.try(:real_name).to_s.split
  end
end
