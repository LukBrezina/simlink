class RegistrationsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]

  def new
    @user = User.new
  end

  # Browsers post the HTML form; AI agents that discover SimLink (e.g. via the
  # Stripe Directory) can POST JSON to self-register and get back ready-to-use
  # credentials plus the app-install link — no payment, no human in the loop.
  def create
    @user = User.new(registration_attributes)

    respond_to do |format|
      if @user.save
        format.html do
          start_new_session_for @user
          redirect_to root_path, notice: "Welcome! Connect your phone to get started."
        end
        format.json { render json: registration_payload, status: :created }
      else
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: { errors: @user.errors.full_messages }, status: :unprocessable_entity }
      end
    end
  end

  private

  # Browsers send a nested `user[...]` form; agents may send flat top-level JSON
  # (or the same nested shape). A missing nickname/password is generated, so an
  # agent can register with an empty body and still receive working credentials.
  def registration_attributes
    source = params[:user].presence || params
    @password = source[:password].presence || SecureRandom.urlsafe_base64(12)
    {
      nickname: source[:nickname].presence || generated_nickname,
      password: @password,
      password_confirmation: source[:password_confirmation].presence
    }.compact
  end

  def generated_nickname
    10.times do
      candidate = "agent-#{SecureRandom.alphanumeric(8).downcase}"
      return candidate unless User.exists?(nickname: candidate)
    end
    "agent-#{SecureRandom.hex(8)}"
  end

  # The JSON an agent hands back to its human: the credentials to sign in, where
  # to get the app, and what to do next. An MCP token can only be minted after a
  # phone is connected and a SIM shared, so that's the final manual step.
  def registration_payload
    {
      nickname: @user.nickname,
      password: @password,
      login_url: new_session_url,
      app_download_url: get_app_url,
      apk_url: apk_download_url,
      mcp_endpoint: "#{request.base_url}/mcp",
      next_steps: [
        "Install the SimLink Android app from app_download_url and sign in with these credentials.",
        "In the app, connect the phone and share a SIM card.",
        "Open the MCP setup screen to mint an MCP token, then connect the agent to mcp_endpoint."
      ]
    }
  end
end
