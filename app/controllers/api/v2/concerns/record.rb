# frozen_string_literal: true

# Shared code for all record-type controllers.
# This will be a long module, by it's nature,
# but we'll need to be careful to extract as much code as possible into services
# rubocop:disable Metrics/ModuleLength
module Api::V2::Concerns::Record
  extend ActiveSupport::Concern

  included do
    before_action :display_permitted_forms
    before_action :instantiate_app_services
    before_action :permit_readable_fields, only: [:index]
    before_action :select_fields_for_index, only: [:index]
  end

  def index
    authorize_index!
    result = search_records
    @total = result[:total]
    @records = result[:records]
    render 'api/v2/records/index'
  end

  def show
    authorize_read!(model_class)
    @record = find_record
    authorize_read!(@record)
    permit_readable_fields
    select_fields_for_show
    render 'api/v2/records/show'
  end

  def create
    authorize_create! && validate_json!
    @record = model_class.new_with_user(current_user, record_params)
    @record.save!
    permit_readable_fields
    select_updated_fields
    status = params.dig(:data, :id).present? ? 204 : 200
    render 'api/v2/records/create', status:
  end

  def update
    @record = find_record
    authorize_update! && validate_json!
    @record.update_properties(current_user, record_params)
    @record.save!
    permit_readable_fields
    select_updated_fields
    render 'api/v2/records/update'
  end

  def destroy
    authorize! :enable_disable_record, model_class
    @record = find_record
    authorize! :read, @record
    @record.update_properties(current_user, record_state: false)
    @record.save!
    render 'api/v2/records/destroy'
  end

  def index_params
    return @index_params if @index_params

    @index_params = params.permit(
      :fields, :order, :order_by, :page, :per, :total,
      :id_search, :query, :query_scope, :phonetic, :phone_number, :format,
      *permitted_index_params(params)
    )
  end

  def json_validation_service
    return @json_validation_service if @json_validation_service

    action_fields_schema = @permitted_field_service.permitted_fields_schema(update?)
    permitted_fields = @permitted_form_fields_service.permitted_fields(
      authorized_roles, model_class.parent_form, module_unique_id, action_name,
      { action_schema_field_names: action_fields_schema.keys }
    )
    permitted_field_values = @permitted_field_values_service.permitted_field_values(permitted_fields)
    @json_validation_service = RecordJsonValidatorService.new(
      fields: permitted_fields, schema_supplement: action_fields_schema, field_values: permitted_field_values
    )
  end

  def validate_json!
    json_validation_service.validate!(record_params)
  end

  def authorized_roles
    @authorized_roles ||= [authorized_user.role]
  end

  def permit_readable_fields
    @permitted_field_names = @permitted_field_service.permitted_field_names(
      module_unique_id, false, false, authorized_roles
    )
  end

  def select_fields_for_show
    @selected_field_names =
      FieldSelectionService.select_fields_to_show(params, model_class, @permitted_field_names, current_user)
  end

  def select_fields_for_index
    params_for_fields = params
    params_for_fields = { fields: 'short', record_search: true } if record_search?
    @selected_field_names = FieldSelectionService.select_fields_to_show(
      params_for_fields, model_class, @permitted_field_names, current_user
    )
  end

  def select_updated_fields
    changes = @record.saved_changes_to_record.keys + @record.saved_changes.except('data', 'record_user_update').keys
    @updated_field_names = changes & @permitted_field_names
  end

  def record_params
    return @record_params.to_h if @record_params.present?

    if params[:data].present?
      strong_params = json_validation_service.strong_params
      @record_params = params.require(:data).permit(strong_params).to_h
      @record_params = @record_params.slice(*record_action_field_names) if restrict_to_record_action?
      @record_params.to_h
    else
      # We send empty data when we add an attachment
      @record_params = {}
    end
  end

  def find_record
    record = model_class.find(params[:id])
    # Alias the record to a more specific name: @child, @incident, @tracing_request
    instance_variable_set("@#{model_class.name.underscore}", record)
  end

  def instantiate_app_services
    @record_data_service = RecordDataService.new
    @permitted_form_fields_service = PermittedFormFieldsService.instance
    @permitted_field_values_service = PermittedFieldValuesService.instance
    @permitted_field_service = PermittedFieldService.new(
      authorized_user,
      model_class,
      @permitted_form_fields_service,
      { action_name: params[:record_action], id_search: params[:id_search] }
    )
  end

  def authorized_user
    current_user
  end

  def query_scope
    current_user.record_query_scope(model_class, record_search?)
  end

  def search_filters
    SearchFilterService.build_filters(index_params, @permitted_field_names)
  end

  def display_permitted_forms
    @display_permitted_forms = false
  end

  def module_unique_id
    return @record.module_id if @record.present?

    params.dig(:data, :module_id)
  end

  private

  def search_records
    search = PhoneticSearchService.search(model_class, search_params)
    { total: search.total, records: search.records }
  rescue ActiveRecord::StatementInvalid => e
    Rails.logger.error(e)
    { total: 0, records: model_class.none }
  end

  def search_params
    {
      query: index_params[:query],
      phonetic: index_params[:phonetic],
      phone_number: index_params[:phone_number],
      filters: search_filters,
      sort: sort_order,
      scope: query_scope,
      pagination:
    }
  end

  def record_search?
    # TODO: We'll have a search_type param instead of three different
    #       id_search, phonetic and phone_number params
    action_name == 'index' && index_params[:query].present? && index_params.slice(
      :id_search, :phonetic, :phone_number
    ).values.include?('true')
  end

  def update?
    action_name == 'update'
  end

  def authorize_create!
    authorize! :create, model_class
  end

  def record_action_field_names
    action = params[:record_action].to_s
    field_names = PermittedFieldService::PERMITTED_FIELDS_FOR_ACTION_SCHEMA[action]&.keys || []
    subform = PermittedFormFieldsService::PERMITTED_SUBFORMS_FOR_ACTION[action]

    validate_record_action_fields!(field_names)
    validate_record_action_subform!(subform)

    subform.present? ? field_names + [subform] : field_names
  end

  def validate_record_action_fields!(field_names)
    return if field_names.empty?
    return if field_names.any? { |field| params[:data]&.key?(field) }

    raise Errors::InvalidRecordJson
  end

  def validate_record_action_subform!(subform)
    return if subform.blank?
    return if params.dig(:data, subform).present?

    raise Errors::InvalidRecordJson
  end

  def restrict_to_record_action?
    update? && params[:record_action].present? && @record.present? && !current_user.can?(:update, @record)
  end

  def authorize_record_action!
    raise Errors::ForbiddenOperation if record_action_field_names.blank?

    authorize!(params[:record_action].to_sym, model_class)
  end

  def authorize_update!
    if params[:record_action].present?
      authorize_record_action!

      unless [Permission::INCIDENT_DETAILS_FROM_CASE,
              Permission::SERVICES_SECTION_FROM_CASE].include?(params[:record_action]) &&
             current_user.can?(:search_owned_by_others, model_class)
        authorize!(:read, @record)
      end
    else
      authorize!(:update, @record)
    end
  end

  def authorize_index!
    authorize!(:index, model_class)
  end

  def authorize_read!(model)
    authorize!(:read, model)
  end

  def permitted_index_params(params)
    permitted_params = []
    params.each do |k, v|
      next unless @permitted_field_names.include?(strip_location_prefix(k))

      permitted_params << (v.is_a?(ActionController::Parameters) ? { k => {} } : k)
    end
    permitted_params
  end

  def strip_location_prefix(param)
    return Field.remove_location_parts(param) if Field.location_prefix?(param)

    param
  end
end
# rubocop:enable Metrics/ModuleLength
