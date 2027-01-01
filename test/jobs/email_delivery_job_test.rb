require "test_helper"

class EmailDeliveryJobTest < ActiveJob::TestCase
  test "delivers a queued email" do
    conference = Conference.create!(name: "Job Test", slug: "job-test", timezone: "Asia/Jakarta")
    conference.email_templates.create!(template_key: "login_link", subject: "Sign in", body: "%{login_url}")
    delivery = EmailDeliveryService.enqueue!(
      conference: conference,
      template_key: "login_link",
      recipient_email: "speaker@example.com",
      variables: { login_url: "https://cfp.idsw.dev/magic_links/token" }
    )

    assert_equal "pending", delivery.status
    assert_enqueued_with(job: EmailDeliveryJob, args: [ delivery ])

    perform_enqueued_jobs

    assert_equal "sent", delivery.reload.status
  end
end
