require 'rails_helper'

RSpec.describe AdministratorNotifications::ChannelNotificationsMailer, type: :mailer do
  let(:inbox_id) { '1423d898-dd31-4c12-9c45-89ebc70ac980' }
  # rubocop:disable RSpec/VerifiedDoubles
  let(:inbox) { double('Inbox', id: inbox_id) }
  let(:role_relation) { double('ActiveRecord::Relation', pluck: ['admin@example.com']) }
  let(:user_relation) { double('ActiveRecord::Relation', where: role_relation) }
  # rubocop:enable RSpec/VerifiedDoubles

  before do
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('MAILER_TYPE', nil).and_return('smtp')
    allow(GlobalConfig).to receive(:get).and_call_original
    allow(GlobalConfig).to receive(:get).with('BRAND_NAME', 'BRAND_URL')
                                        .and_return('BRAND_NAME' => 'Paralax IA', 'BRAND_URL' => 'https://crm.paralax.ia.br')
    allow(User).to receive(:joins).with(:roles).and_return(user_relation)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('FRONTEND_URL', '').and_return('https://crm.paralax.ia.br')
    allow(ENV).to receive(:fetch).with('FRONTEND_URL', nil).and_return('https://crm.paralax.ia.br')
  end

  it 'links whatsapp_disconnect notifications to /channels/:id/settings' do
    # Business Rule: WhatsApp disconnect emails must direct admins to the active
    # frontend channel settings route (/channels/:id/settings), never the legacy path.
    mail = described_class.whatsapp_disconnect(inbox).deliver_now

    expect(mail.body.encoded).to include("https://crm.paralax.ia.br/channels/#{inbox_id}/settings")
    expect(mail.body.encoded).not_to include('/app/settings/inboxes/')
  end

  it 'strips trailing slashes from FRONTEND_URL when building inbox_url' do
    # Business Rule: Channel notification URLs must normalize trailing slashes on
    # FRONTEND_URL so generated links never contain double slashes before /channels/.
    allow(ENV).to receive(:fetch).with('FRONTEND_URL', '').and_return('https://crm.paralax.ia.br/')
    allow(ENV).to receive(:fetch).with('FRONTEND_URL', nil).and_return('https://crm.paralax.ia.br/')

    mail = described_class.whatsapp_disconnect(inbox).deliver_now

    expect(mail.body.encoded).to include("https://crm.paralax.ia.br/channels/#{inbox_id}/settings")
    expect(mail.body.encoded).not_to include('//channels/')
  end

  %i[facebook_disconnect instagram_disconnect email_disconnect].each do |mailer_action|
    it "links #{mailer_action} notifications to /channels/:id/settings" do
      # Business Rule: All channel disconnect administrator notifications must link
      # to /channels/:id/settings where admins can reconnect the channel.
      mail = described_class.public_send(mailer_action, inbox).deliver_now

      expect(mail.body.encoded).to include("https://crm.paralax.ia.br/channels/#{inbox_id}/settings")
      expect(mail.body.encoded).not_to include('/app/settings/inboxes/')
    end
  end
end
