# Registered in ApplicationMailer as its own delivery method. With `:smtp`, ActionMailer would merge the SMTP_*
# environment settings into ours.
class InstallationSmtpSettings::Delivery < Mail::SMTP
  include SafeMailServer::SmtpDelivery
end
