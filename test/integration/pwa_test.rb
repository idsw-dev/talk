require "test_helper"

class PwaTest < ActionDispatch::IntegrationTest
  test "homepage offers branded installation and manifest has real phone icons" do
    Conference.destroy_all
    conference = Conference.create!(name: "IDSW", slug: "pwa-home", timezone: "Asia/Jakarta")
    get root_path
    assert_redirected_to public_cfp_path(conference.slug)
    follow_redirect!
    assert_select "link[rel='manifest']"
    assert_select "link[rel='apple-touch-icon'][sizes='180x180'][href='/icons/apple-touch-icon.png']"
    assert_select "meta[name='theme-color'][content='#061638']"
    assert_select "[data-pwa-install-target='panel'] img[alt='IDSW Talk app icon']"
    assert_select "button", text: "Add to Home Screen"
    get pwa_manifest_path(format: :json)
    manifest = response.parsed_body
    assert_equal "/", manifest.fetch("start_url")
    assert_equal "IDSW Talk", manifest.fetch("short_name")
    assert_equal "standalone", manifest.fetch("display")
    assert manifest.fetch("icons").any? { |icon| icon.fetch("purpose") == "maskable" }
    { "icon-192.png" => 192, "icon-512.png" => 512, "maskable-512.png" => 512, "apple-touch-icon.png" => 180 }.each do |name, size|
      png = File.binread(Rails.root.join("public/icons", name))
      assert_equal [ size, size ], png.byteslice(16, 8).unpack("NN")
    end
  end
end
