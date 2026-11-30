class ApiTokensController < ApplicationController
  def index
    @api_token = ApiToken.new
    @api_tokens = Current.user.api_tokens.order(:created_at, :id)
  end

  def create
    @api_token, @secret = ApiToken.issue(user: Current.user, name: params.expect(api_token: [ :name ])[:name])
    no_store
    render :show, status: :created
  rescue ActiveRecord::RecordInvalid => error
    @api_token = error.record
    @api_tokens = Current.user.api_tokens.order(:created_at, :id)
    render :index, status: :unprocessable_content
  end

  def destroy
    Current.user.api_tokens.find(params[:id]).update!(revoked_at: Dockets::Clock.now)
    redirect_to api_tokens_path, status: :see_other
  end
end
