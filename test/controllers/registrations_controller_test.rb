require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "an agent can self-register over JSON and gets credentials + app link" do
    assert_difference -> { User.count }, 1 do
      post registration_path, params: { nickname: "agent-smith", password: "supersecret" }, as: :json
    end
    assert_response :created
    body = JSON.parse(@response.body)
    assert_equal "agent-smith", body["nickname"]
    assert_equal "supersecret", body["password"]
    assert_match %r{/session/new\z}, body["login_url"]
    assert_match %r{/get\z}, body["app_download_url"]
    assert_match %r{/download/simlink\.apk\z}, body["apk_url"]
    assert_match %r{/mcp\z}, body["mcp_endpoint"]
    assert body["next_steps"].is_a?(Array)
  end

  test "JSON registration with an empty body mints a working nickname + password" do
    assert_difference -> { User.count }, 1 do
      post registration_path, params: {}, as: :json
    end
    assert_response :created
    body = JSON.parse(@response.body)
    assert_match(/\Aagent-/, body["nickname"])
    assert body["password"].present?
    # the minted credentials actually authenticate
    assert User.find_by(nickname: body["nickname"]).authenticate(body["password"])
  end

  test "JSON registration with a taken nickname returns 422 with errors" do
    post registration_path, params: { nickname: users(:one).nickname, password: "supersecret" }, as: :json
    assert_response :unprocessable_entity
    assert_match(/Nickname/i, JSON.parse(@response.body)["errors"].join)
  end

  test "JSON registration does not start a browser session" do
    post registration_path, params: { password: "supersecret" }, as: :json
    assert_response :created
    assert_nil cookies[:session_id].presence
  end

  test "the HTML form still creates an account and signs the user in" do
    assert_difference -> { User.count }, 1 do
      post registration_path, params: {
        user: { nickname: "webby", password: "supersecret", password_confirmation: "supersecret" }
      }
    end
    assert_redirected_to root_path
    assert cookies[:session_id].present?
  end
end
