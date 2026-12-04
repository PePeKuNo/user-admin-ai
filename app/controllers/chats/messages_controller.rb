class Chats::MessagesController < ApplicationController
  rate_limit to: 15, within: 1.minute,
    with: -> { render json: { error: "Too many questions in a row. Wait a minute and try again." }, status: :too_many_requests }

  # POST /chat/messages { content: "question" } -> { reply: "text", actions: [...] }
  def create
    question = params[:content].to_s.strip
    return render json: { error: "Type a question first." }, status: :unprocessable_content if question.empty?

    reply = current_chat!.ask(question.truncate(2000))
    render json: { reply: reply.text, actions: reply.actions }
  rescue Chat::NotConfigured, OpenAI::Errors::AuthenticationError, OpenAI::Errors::PermissionDeniedError
    render json: { error: "The AI service is not configured (check AI_API_KEY)." }, status: :service_unavailable
  rescue OpenAI::Errors::RateLimitError
    render json: { error: "The free AI quota is used up for the moment. Wait a minute and try again." }, status: :too_many_requests
  rescue OpenAI::Errors::APIStatusError => e
    Rails.logger.error("AI API error #{e.status}: #{e.message}")
    render json: { error: "The AI service returned an error (#{e.status}). Try again." }, status: :bad_gateway
  rescue OpenAI::Errors::APIConnectionError
    render json: { error: "Can't reach the AI service. Try again." }, status: :service_unavailable
  end
end
