module Api
  # Plain REST twin of the MCP tools, for agents/scripts that don't speak MCP.
  # Auth: the same `Authorization: Bearer <mcp_token>` (or `?token=`) as /mcp.
  # Responses are the MCP tools' structuredContent, unchanged.
  class SmsController < ActionController::API
    before_action :authenticate!

    # POST /api/sms  {"to": "+420…", "body": "…"}  -> 202 queued message
    def create
      invoke("send_sms", { to: params[:to], body: params[:body] }, status: :accepted)
    end

    # GET /api/sms?limit=&since=  -> recently sent messages + status
    def index
      invoke("list_messages", { limit: params[:limit], since: params[:since] })
    end

    # POST /api/sms/fetch  {"box","limit","since","address"}  -> 202 {request_id, pending: true}
    def fetch
      invoke("fetch_sms", params.slice(:box, :limit, :since, :address).permit!.to_h, status: :accepted)
    end

    # GET /api/sms/fetch/:id  -> 202 while pending, 200 with messages once the phone answered
    def fetch_result
      result = handler.invoke("fetch_sms", request_id: params[:id])
      render json: result, status: result[:pending] ? :accepted : :ok
    rescue Mcp::ToolError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    private

    def invoke(tool, args, status: :ok)
      render json: handler.invoke(tool, args), status: status
    rescue Mcp::ToolError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def handler
      @handler ||= Mcp::Handler.new(@mcp_token)
    end

    def authenticate!
      raw = request.authorization.to_s[/\ABearer\s+(.+)\z/i, 1].presence || params[:token].presence
      @mcp_token = McpToken.authenticate(raw)
      return if @mcp_token

      response.set_header("WWW-Authenticate", 'Bearer realm="sms-for-agents"')
      render json: { error: "unauthorized" }, status: :unauthorized
    end
  end
end
