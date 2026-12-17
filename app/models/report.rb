# frozen_string_literal: true

# Configurable reports for aggregating data over Primero records.
# rubocop:disable Metrics/ClassLength
class Report < ApplicationRecord
  include LocalizableJsonProperty
  include ConfigurationRecord

  REPORTABLE_FIELD_TYPES = [
    # Field::TEXT_FIELD,
    # Field::TEXT_AREA,
    Field::RADIO_BUTTON,
    Field::SELECT_BOX,
    Field::NUMERIC_FIELD,
    Field::DATE_FIELD,
    # Field::DATE_RANGE,
    Field::TICK_BOX,
    Field::TALLY_FIELD
  ].freeze

  AGGREGATE_COUNTS_FIELD_TYPES = [
    Field::NUMERIC_FIELD,
    Field::TALLY_FIELD
  ].freeze

  AGE = 'age'
  DAY = 'date' # eg. 13-Jan-2015
  WEEK = 'week' # eg. Week 2 Jan-2015
  MONTH = 'month' # eg. Jan-2015
  YEAR = 'year' # eg. 2015
  DATE_RANGES = [DAY, WEEK, MONTH, YEAR].freeze
  DATE_FORMAT = 'YYYY-MM-DD'
  DATE_TIME_FORMAT = 'YYYY-MM-DD"T"HH24:MI:SS'
  INCOMPLETE_DATA = 'incomplete_data'

  localize_properties :name, :description

  # TODO: Currently it's not worth trying to save off the report data.
  #      The report builds a value hash with an array of strings as keys. CouchDB/CouchRest converts this array to
  #      a string. Not clear what benefit could be gained by storing the data but converting keys to strings on the fly
  #      when rendering the graph and table. So for now we will rebuild the data.
  attr_accessor :data, :registry_records
  attr_accessor :add_default_filters, :aggregate_by_ordered, :disaggregate_by_ordered, :permission_filter

  self.unique_id_from_attribute = 'name_en'

  alias_attribute :graph, :is_graph

  validates :record_type, presence: true
  validates :aggregate_by, presence: true
  validate :validate_modules_present
  validate :validate_name_in_base_language

  before_create :generate_unique_id
  before_save :apply_default_filters

  def self.new_with_properties(report_params)
    report = Report.new(report_params.except(:name, :description, :fields))
    report.name_i18n = report_params[:name]
    report.description_i18n = report_params[:description]
    report.aggregate_by = ReportFieldService.aggregate_by_from_params(report_params)
    report.disaggregate_by = ReportFieldService.disaggregate_by_from_params(report_params)
    report
  end

  def validate_name_in_base_language
    return if name_en.present?

    errors.add(:name, I18n.t('errors.models.report.name_presence'))
  end

  def update_properties(report_params)
    report_params = report_params.with_indifferent_access if report_params.is_a?(Hash)
    converted_params = FieldI18nService.convert_i18n_properties(Report, report_params)
    merged_props = FieldI18nService.merge_i18n_properties(attributes, converted_params)
    assign_attributes(report_params.except(:name, :description, :fields).merge(merged_props))
    return unless report_params[:fields]

    self.aggregate_by = ReportFieldService.aggregate_by_from_params(report_params)
    self.disaggregate_by = ReportFieldService.disaggregate_by_from_params(report_params)
  end

  def modules
    @modules ||= PrimeroModule.all(keys: [module_id]).all if module_id.present?
  end

  def build_report
    results = ActiveRecord::Base.connection.execute(build_query).to_a
    @registry_record_ids = []
    self.data = results.each_with_object({}) { |result, acc| write_result(result, acc) }
    # Fetch the registry records associated with the report data. We don't expect a lot of registry records.
    self.registry_records = RegistryRecord.where(id: @registry_record_ids) if @registry_record_ids.present?
    data
  end

  def write_result(result, data_hash)
    field_queries.reduce(data_hash) do |acc, field_query|
      fill_lookup_rows(acc, field_query) unless exclude_empty_rows?
      value = result[field_query.column_alias.delete('"')]
      break if value.blank?

      @registry_record_ids << value if field_query.field.type == Field::REGISTRY && value != INCOMPLETE_DATA
      write_field_data(acc, value, result, field_query)
    end
  end

  def write_field_data(field_hash, value, result, field_query)
    if field_hash[value].present?
      field_hash[value]['_total'] += result['total']
    else
      field_hash[value] = { '_total' => result['total'] }
    end

    write_query_filters(field_hash, value, field_query)
    field_hash[value]
  end

  def fill_lookup_rows(field_acc, field_query)
    lookup_values = field_query.field.options_list(locale: I18n.locale, lookups:)
    return unless lookup_values.is_a?(Array)

    lookup_values&.each do |lookup_value|
      next unless field_acc[lookup_value['id']].blank?

      field_acc[lookup_value['id']] = { '_total' => 0 }
      write_query_filters(field_acc, lookup_value['id'], field_query)
    end
  end

  def write_query_filters(field_hash, value, field_query)
    return if nested_model?

    parent_query = field_hash['query'] || query_filters
    field_hash[value]['query'] ||= []
    field_hash[value]['query'] |= nest_repeated_filters(parent_query + build_query_filter(field_query, value))
  end

  def build_query_filter(field_query, value)
    return ["#{field_query.field.name}=is_null"] if value == INCOMPLETE_DATA
    return ["#{field_query.field.name}=#{value}"] unless field_query.respond_to?(:admin_level)

    ["loc:#{field_query.field.name}#{field_query.admin_level}=#{value}"]
  end

  def nest_repeated_filters(filters)
    counts = filters.map { |filter| filter.split('=', 2).first }.tally
    index = filters.count { |filter| filter.match?(/and\[\d+\]/) }
    filters.map do |pair|
      key, value = pair.split('=', 2)
      next pair unless counts[key] > 1

      filter = "and[#{index}][#{key}]=#{value}"
      index += 1
      filter
    end
  end

  def lookups
    sources = pivots_map.values.each_with_object([]) do |(field), acc|
      acc << field.option_strings_source.split.last if field.option_strings_source.present?
    end

    @lookups ||= Lookup.where(unique_id: sources)
  end

  def model
    @model ||= PrimeroModelService.to_model(record_type)
  end

  def build_query
    query = nested_model? ? join_nested_model : model
    query = select_fields(query)
    query = apply_filters(query)
    query = query.group(group_by_fields)
    query = query.order(sort_fields)
    query.to_sql
  end

  def nested_model?
    model.try(:parent_record_type).present?
  end

  def join_nested_model
    model.parent_record_type.joins(
      ActiveRecord::Base.sanitize_sql_for_conditions(
        ["CROSS JOIN jsonb_array_elements(data->'%s') as %s", model.record_field_name, nested_model_alias]
      )
    )
  end

  def nested_model_alias
    return unless model.respond_to?(:parent_record_type)

    model.record_field_name.split('_').map(&:first).join
  end

  def group_by_fields
    (sort_fields + column_names).uniq
  end

  def column_names
    @column_names ||= field_queries.map(&:column_alias)
  end

  def sort_fields
    @sort_fields ||= field_queries.map(&:sort_alias)
  end

  def field_queries
    @field_queries ||= pivots_map.entries.map { |(pivot, field)| build_query_for(field, pivot) }
  end

  def build_query_for(field, pivot)
    case field.type
    when Field::DATE_FIELD then build_date_field_query(field)
    when Field::NUMERIC_FIELD then build_numeric_field_query(field)
    when Field::SELECT_BOX then build_select_box_query(field, pivot)
    else
      build_field_query(field)
    end
  end

  def build_select_box_query(field, pivot)
    return build_location_field_query(field, pivot) if field.option_strings_source == 'Location'

    build_field_query(field)
  end

  def build_location_field_query(field, pivot)
    Reports::FieldQueries::LocationFieldQuery.new(
      field:, record_field_name: record_field_name(field), admin_level: pivot&.last.to_i
    )
  end

  def build_date_field_query(field)
    Reports::FieldQueries::DateFieldQuery.new(
      record_field_name: record_field_name(field), field:, group_by: group_dates_by
    )
  end

  def build_numeric_field_query(field)
    Reports::FieldQueries::NumericFieldQuery.new(
      { field:, record_field_name: record_field_name(field), range: AgeRangeService.primary_age_ranges(module_id) }
    )
  end

  def build_field_query(field)
    Reports::FieldQueries::FieldQuery.new(field:, record_field_name: record_field_name(field))
  end

  def record_field_name(field)
    return unless nested_model_alias.present?
    return if model.parent_record_type.minimum_reportable_fields.values.flatten.include?(field.name)

    nested_model_alias
  end

  def apply_filters(query)
    filter_query = query
    if model.try(:parent_record_type).present?
      filter_query = apply_filters_for_nested_model(filter_query)
    else
      search_filters.each { |filter| filter_query = filter_query.where(filter.query) }
    end

    filter_query = apply_permission_filter(filter_query)
    apply_module_filter(filter_query)
  end

  def apply_filters_for_nested_model(query)
    filters.reduce(query) do |current_query, filter|
      field = filter_fields[filter['attribute']]
      current_query.where(
        Reports::FilterFieldQuery.build(field:, filter:, record_field_name: record_field_name(field))
      )
    end
  end

  def apply_permission_filter(query)
    return query unless permission_filter.present?

    query.where(Reports::FilterFieldQuery.build(permission_filter:))
  end

  def apply_module_filter(query)
    query.where(srch_module_id: module_id)
  end

  def validate_modules_present
    if module_id.present? && module_id.length >= 1
      if module_id.split('-').first != 'primeromodule'
        errors.add(:module_id, I18n.t('errors.models.report.module_syntax'))
      end
    else
      errors.add(:module_id, I18n.t('errors.models.report.module_presence'))
    end
  end

  def apply_default_filters
    return unless add_default_filters

    self.filters ||= []
    default_filters = model.report_filters
    self.filters = (filters + default_filters).uniq
  end

  def search_filters
    @search_filters ||= Reports::ReportFilterService.build_filters(filters, filters_map)
  end

  def query_filters
    return @query_filters unless @query_filters.nil?

    permission_filters = ["module_id=#{module_id}", permission_search_filter.to_s].compact_blank
    @query_filters = if nested_model?
                       []
                     else
                       Reports::ReportFilterService.query_strings(filters, filters_map) + permission_filters
                     end
    @query_filters
  end

  def permission_search_filter
    return unless permission_filter.present?

    SearchFilters::TextList.new(field_name: permission_filter['attribute'], values: permission_filter['value'])
  end

  def pivots_map
    @pivots_map ||= build_fields_map(pivots, pivot_fields)
  end

  def pivot_fields
    @pivot_fields ||= fields_by_name(pivots)
  end

  def pivots
    (aggregate_by || []) + (disaggregate_by || [])
  end

  def filters_map
    @filters_map ||= build_fields_map(filter_attributes, filter_fields)
  end

  def filter_fields
    @filter_fields ||= fields_by_name(filter_attributes)
  end

  def filter_attributes
    filters.map { |filter| filter['attribute'] }
  end

  def fields_by_name(field_names)
    Field.find_by_name(field_names).group_by(&:name).transform_values(&:first)
  end

  def build_fields_map(field_names, fields)
    field_names.to_h do |field_name|
      field = fields[field_name] || fields[Field.remove_location_parts(field_name)]
      [field_name, field]
    end.compact
  end

  def select_fields(query)
    select_queries = field_queries.map(&:to_sql) + ['COUNT(*) AS total']
    query.select(Arel.sql(ActiveRecord::Base.sanitize_sql(select_queries.join(",\n"))))
  end
end
# rubocop:enable Metrics/ClassLength
