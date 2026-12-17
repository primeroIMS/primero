# frozen_string_literal: true

# Transform report filters to search filters
class Reports::ReportFilterService
  attr_accessor :filters, :filters_map, :destringify_service

  class << self
    def build_filters(filters, filters_map)
      service = Reports::ReportFilterService.new(filters, filters_map)
      service.build_filters
    end

    def query_strings(filters, filters_map)
      new(filters, filters_map).query_strings
    end
  end

  def initialize(filters, filters_map)
    self.filters = filters
    self.filters_map = filters_map
    self.destringify_service = DestringifyService.new
  end

  # rubocop:disable Metrics/AbcSize
  def build_filters
    filters.map do |filter|
      field = filters_map[filter['attribute']]
      filter = filter.merge('value' => destringify_service.destringify(filter['value'], false))
      next(SearchFilters::NotNull.new(field_name: filter['attribute'])) if filter['constraint'] == 'not_null'
      next(build_location_filter(filter, field)) if field.location? || field.reporting_location?
      next(build_array_filter(filter, field)) if filter['value'].is_a?(Array) && filter['value'].size >= 1

      build_filter(filter, field)
    end
  end
  # rubocop:enable Metrics/AbcSize

  def query_strings
    ranges = date_range_queries
    filters.zip(build_filters).map { |filter, search_filter| ranges[filter] || search_filter.to_s }.uniq
  end

  def date_range_queries
    bounds = filters.select { |filter| date_bound_filter?(filter) }.group_by { |filter| filter['attribute'] }
    bounds.each_with_object({}) do |(attribute, field_filters), queries|
      range = date_range_query(attribute, field_filters)
      field_filters.each { |filter| queries[filter] = range } if range
    end
  end

  def date_bound_filter?(filter)
    filters_map[filter['attribute']].type == Field::DATE_FIELD && %w[> >= < <=].include?(filter['constraint'])
  end

  def date_range_query(attribute, bounds)
    lower_bounds = bounds.select { |filter| %w[> >=].include?(filter['constraint']) }
    upper_bounds = bounds.select { |filter| %w[< <=].include?(filter['constraint']) }
    return if lower_bounds.empty? || upper_bounds.empty?

    SearchFilters::DateRange.new(
      field_name: attribute, from: date_bound(lower_bounds, :max), to: date_bound(upper_bounds, :min)
    ).to_s
  end

  def date_bound(bounds, operation)
    bounds.map { |filter| destringify_service.destringify(filter['value'], false) }.public_send(operation)
  end

  # rubocop:disable Metrics/MethodLength
  def build_filter(filter, field)
    case field.type
    when Field::DATE_FIELD
      SearchFilters::DateValue.new(
        field_name: filter['attribute'], value: filter['value'], operator: filter['constraint'],
        date_include_time: field.date_include_time
      )
    when Field::TICK_BOX, Field::RADIO_BUTTON
      SearchFilters::BooleanValue.new(field_name: filter['attribute'], value: filter['value'])
    when Field::NUMERIC_FIELD
      SearchFilters::Value.new(field_name: filter['attribute'], value: filter['value'], operator: filter['constraint'])
    else
      SearchFilters::TextValue.new(field_name: filter['attribute'], value: filter['value'])
    end
  end
  # rubocop:enable Metrics/MethodLength

  def build_array_filter(filter, field)
    case field.type
    when Field::TICK_BOX, Field::RADIO_BUTTON
      SearchFilters::BooleanList.new(field_name: filter['attribute'], values: filter['value'])
    when Field::NUMERIC_FIELD
      SearchFilters::ValueList.new(field_name: filter['attribute'], values: filter['value'])
    else
      SearchFilters::TextList.new(field_name: filter['attribute'], values: filter['value'])
    end
  end

  def build_location_filter(filter, field)
    if filter['value'].is_a?(Array) && filter['value'].size >= 1
      return SearchFilters::LocationList.new(field_name: field.name, values: filter['value'])
    end

    SearchFilters::Location.new(field_name: field.name, value: filter['value'])
  end
end
