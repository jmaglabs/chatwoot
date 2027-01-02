require 'rails_helper'

RSpec.describe ShortLinks::Destination do
  def clean(text)
    described_class.clean(text)
  end

  # What was typed goes through `clean` before it is read, as it does in a link.
  def opens?(text)
    !described_class.uri(clean(text)).nil?
  end

  describe 'how it is kept' do
    it 'gets https:// when no protocol was typed, and keeps the one that was' do
      expect(clean(' shop.example.com/offer ')).to eq('https://shop.example.com/offer')
      expect(clean('http://shop.example.com/a?b=1#c')).to eq('http://shop.example.com/a?b=1#c')
    end

    it 'is as a browser sends it: accents and spaces encoded' do
      expect(clean('https://Shop.Example.com/promoção de verão?q=olá mundo'))
        .to eq('https://shop.example.com/promo%C3%A7%C3%A3o%20de%20ver%C3%A3o?q=ol%C3%A1%20mundo')
    end

    it 'keeps byte by byte what came already encoded, which some sites tell apart' do
      ['https://shop.example.com/a%2Bb.pdf?file=a%2Fb&x=%e3', 'https://shop.example.com/Cata%CC%81logo.pdf',
       'https://shop.example.com/p;v=1?x=1;y=2&next=https%3A%2F%2Fother.example%2F%3Fa%3D1%26b%3D2', 'https://shop.example.com/a/../b/./c',
       'https://shop.example.com/a?b=[1]&c={2}|3', 'https://shop.example.com/?a=1&a=2&&b', 'http://203.0.113.10:8080/a+b?c=d+e#f'].each do |url|
        expect(clean(url)).to eq(url)
      end
    end

    it 'encodes only what a browser would: what is not of an address, and a percent sign that encodes nothing' do
      {
        'https://shop.example.com/100%/a?b=10%&c=%zz' => 'https://shop.example.com/100%25/a?b=10%25&c=%25zz',
        'https://shop.example.com/a#b#c' => 'https://shop.example.com/a#b%23c',
        %q(https://shop.example.com/a?b=<i>"'`) => 'https://shop.example.com/a?b=%3Ci%3E%22%27%60',
        'https://shop.example.com/a[1]/{b}|c^d' => 'https://shop.example.com/a%5B1%5D/%7Bb%7D%7Cc%5Ed',
        "https://shop.example.com/a\u200Bb" => 'https://shop.example.com/a%E2%80%8Bb'
      }.each do |typed, kept|
        expect(clean(typed)).to eq(kept), typed
      end
    end

    it 'writes the name of the site as every browser reads it' do
      {
        'HTTPS://Shop.Example.COM:443/Path?Q=1' => 'https://shop.example.com/Path?Q=1',
        'http://shop.example.com:80' => 'http://shop.example.com/',
        'https://shop.example.com?a=1' => 'https://shop.example.com/?a=1',
        'https://shop.example.com./a' => 'https://shop.example.com/a',
        'https://lojá.example.com/a' => 'https://xn--loj-gla.example.com/a',
        'shop.example.com:8080/a' => 'https://shop.example.com:8080/a',
        'https://[2001:DB8::1]:8443/a' => 'https://[2001:db8::1]:8443/a'
      }.each do |typed, kept|
        expect(clean(typed)).to eq(kept), typed
      end
    end

    it 'leaves as it came what it cannot read, and does not read at all what is too long' do
      ['', "https://shop.example.com/a\u0000b", "https://shop.example.com/a\tb", 'https://[::1', 'https://shop example.com/a'].each do |text|
        expect(clean(text)).to eq(text), text.inspect
      end
      expect(clean(nil)).to eq('')
      expect(clean("https://shop.example.com/\xFF".b.force_encoding('UTF-8'))).to eq('https://shop.example.com/%EF%BF%BD')

      allow(Addressable::URI).to receive(:parse).and_call_original
      long = "shop.example.com/#{'a' * described_class::MAX_SIZE}"
      expect(clean(long)).to eq(long)
      expect(Addressable::URI).not_to have_received(:parse)
    end
  end

  describe 'which ones a link opens' do
    it 'is an address of the web, and nothing else' do
      ['javascript:alert(1)', 'data:text/html,<script>alert(1)</script>', 'ftp://files.example.com/a', 'file:///etc/passwd',
       'mailto:someone@example.com', 'https://user:secret@shop.example.com', 'https://intranet/page', '//shop.example.com', 'https://',
       "https://shop.example.com/a\nb", 'https://shop.example.com:port/', 'tel:+5511999990000', '', nil].each do |url|
        expect(opens?(url)).to be(false), url.inspect
      end
      ['https://shop.example.com', 'http://203.0.113.10:8080/a', 'https://sub.shop.example.com/a/b?c=d&e=f#g', 'shop.example.com',
       'https://[2001:db8::1]/a', 'https://shop_1.example.com/a'].each do |url|
        expect(opens?(url)).to be(true), url
      end
    end

    it 'has the name of a site that every browser reads the same way' do
      ['https://shop.example.com\\x', 'https://shop.example.com%2Fx/', 'https://shop example.com/a', 'https://shop.example.com\\@evil.example/',
       'https://evil.example\\@shop.example.com/', 'https://shop..example.com/a', 'https://.example.com/a', 'https://2130706433/',
       'https://localhost/', 'localhost:3000/a', 'https:/shop.example.com/a', 'https:shop.example.com/a', 'https:///shop.example.com/a',
       'http://http://shop.example.com', 'https://[::1', "https://shop.example.com/a\tb", "https://shop.example.com/a\u0000b"].each do |url|
        expect(opens?(url)).to be(false), url
      end
    end

    # The reader of addresses lets a space and the control characters through after the question mark.
    it 'has no control character and no space left anywhere, also where the reader of addresses lets them through' do
      ["https://shop.example.com/a?b=\u0000c", "https://shop.example.com/a?b=1\r\nSet-Cookie: c=1", "https://shop.example.com/a?b=\tc",
       "https://shop.example.com/a?b=\u007Fc", "https://shop.example.com/a?b=\u001Bc"].each do |url|
        expect(opens?(url)).to be(false), url.inspect
      end
      expect(described_class.uri('https://shop.example.com/a?b=c d')).to be_nil
      expect(clean('https://shop.example.com/a?b=c d')).to eq('https://shop.example.com/a?b=c%20d')
    end

    it 'gives the address read, for who needs a part of it' do
      expect(described_class.uri('https://shop.example.com:8443/a?b=1')).to have_attributes(host: 'shop.example.com', port: 8443, path: '/a')
    end
  end
end
