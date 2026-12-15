# GPS API Verification (Step 0)

- তারিখ: 2026-12-14T19:47:24.622Z
- সফল পদ্ধতি: A (API user_api_hash)
- কোনো command পাঠানো হয়নি, কিছু বদলানো/মোছা হয়নি।
- Password, hash, IMEI, ফোন, lat/lng value এখানে লেখা হয়নি (শুধু field নাম ও ধরন)।

## Endpoint ফলাফল
| Endpoint | HTTP status | Note |
|---|---|---|
| POST /api/login | 200 | user_api_hash পাওয়া গেছে |
| get_devices | 200 | OK |
| devices_groups | 200 | OK |
| get_alerts | 200 | OK |
| get_reports_types | 200 | OK |
| get_reports | 200 | OK |
| sharing | 200 | OK |
| get_user_drivers | 200 | OK |
| get_sensors | 200 | OK |
| get_services | 200 | OK |
| get_events | 200 | OK |
| get_history | 200 | OK |
| send_command_data / send_gprs_command | - | পরীক্ষায় command পাঠানো হয়নি (নিরাপত্তা নিয়ম) |
| POST generate_report | - | পরীক্ষায় report তৈরি করা হয়নি (কোনো পরিবর্তন নয়) |
| geocoder (address) | - | আলাদা geocoder endpoint যাচাই বাকি; প্রয়োজনে server-side Nominatim ব্যবহার করা হবে |

## Move / Idle / Stop / Offline / Inactive / Never connected — সম্ভাব্য ভিত্তি
- `online`: distinct values (first 50 devices) = offline
- `engine_status`: distinct values (first 50 devices) = (খালি)

## Response shape (field নাম ও ধরন)
### POST /api/login
```
{status: number, user_api_hash: <hidden>, permissions: {devices: {view: boolean, edit: boolean, remove: boolean}, beacons: {view: boolean, edit: boolean, remove: boolean}, alerts: {view: boolean, edit: boolean, remove: boolean}, events: {view: boolean, edit: boolean, remove: boolean}, geofences: {view: boolean, edit: boolean, remove: boolean}, routes: {view: boolean, edit: boolean, remove: boolean}, poi: {view: boolean, edit: boolean, remove: boolean}, reports: {view: boolean, edit: boolean, remove: boolean}, drivers: {view: boolean, edit: boolean, remove: boolean}, custom_events: {view: boolean, edit: boolean, remove: boolean}, user_gprs_templates: <hidden>, user_sms_templates: <hidden>, sms_gateway: {view: boolean, edit: boolean, remove: boolean}, send_command: {view: boolean, edit: boolean, remove: boolean}, history: {view: boolean, edit: boolean, remove: boolean}, maintenance: {view: boolean, edit: boolean, remove: boolean}, camera: {view: boolean, edit: boolean, remove: boolean}, device_camera: {view: boolean, edit: boolean, remove: boolean}, tasks: {view: boolean, edit: boolean, remove: boolean}, task_sets: {view: boolean, edit: boolean, remove: boolean}, chat: {view: boolean, edit: boolean, remove: boolean}, media_categories: {view: boolean, edit: boolean, remove: boolean}, forwards: {view: boolean, edit: boolean, remove: boolean}, device.imei: <hidden>, device.sim_number: {view: boolean, edit: boolean, remove: boolean}, device.forward: {view: boolean, edit: boolean, remove: boolean}, device.protocol: {view: boolean, edit: boolean, remove: boolean}, device.expiration_date: {view: boolean, edit: boolean, remove: boolean}, device.installation_date: <hidden>, device.sim_activation_date: {view: boolean, edit: boolean, remove: boolean}, device.sim_expiration_date: {view: boolean, edit: boolean, remove: boolean}, device.msisdn: {view: boolean, edit: boolean, remove: boolean}, device.custom_fields: {view: boolean, edit: boolean, remove: boolean}, device.device_type_id: {view: boolean, edit: boolean, remove: boolean}, device.authentication: {view: boolean, edit: boolean, remove: boolean}, device.model_id: {view: boolean, edit: boolean, remove: boolean}, sharing: {view: boolean, edit: boolean, remove: boolean}, checklist_template: <hidden>, checklist: {view: boolean, edit: boolean, remove: boolean}, checklist_activity: {view: boolean, edit: boolean, remove: boolean}, checklist_qr_code: {view: boolean, edit: boolean, remove: boolean}, checklist_qr_pre_start_only: {view: boolean, edit: boolean, remove: boolean}, checklist_optional_image: {view: boolean, edit: boolean, remove: boolean}, device_configuration: {view: boolean, edit: boolean, remove: boolean}, device_route_types: {view: boolean, edit: boolean, remove: boolean}, device_expenses: {view: boolean, edit: boolean, remove: boolean}, call_actions: {view: boolean, edit: boolean, remove: boolean}, widget_template_webhook: <hidden>, custom_device_add: {view: boolean, edit: boolean, remove: boolean}, external_url: {view: boolean, edit: boolean, remove: boolean}, users: {view: boolean, edit: boolean, remove: boolean}, user.login_token: <hidden>, user.client_id: {view: boolean, edit: boolean, remove: boolean}, user.login_periods: {view: boolean, edit: boolean, remove: boolean}, user.only_one_session: {view: boolean, edit: boolean, remove: boolean}}}
```
### get_devices
```
[{id: number, title: string(len=9), items: [{...}]}]
```
### devices_groups
```
{pagination: {total: number, per_page: number, current_page: number, last_page: number, next_page_url: null, prev_page_url: null}}
```
### get_alerts
```
{status: number, items: {alerts: []}}
```
### get_reports_types
```
{status: number, items: [{type: number, name: string(len=19), formats: [...], fields: [...], validation: {...}, parameters: []}]}
```
### get_reports
```
{status: number, items: {reports: {current_page: number, data: [], first_page_url: string(len=50), from: null, last_page: number, last_page_url: string(len=50), links: [...], next_page_url: null, path: string(len=43), per_page: number, prev_page_url: null, to: null, total: number, url: string(len=43)}, types: [{...}]}}
```
### sharing
```
{data: [], pagination: {total: number, per_page: number, current_page: number, last_page: number, next_page_url: null, prev_page_url: null}}
```
### get_user_drivers
```
{items: {drivers: {current_page: number, data: [], first_page_url: string(len=55), from: null, last_page: number, last_page_url: string(len=55), links: [...], next_page_url: null, path: string(len=48), per_page: number, prev_page_url: null, to: null, total: number, url: string(len=48)}}, status: number}
```
### get_sensors
```
{current_page: number, data: [], first_page_url: string(len=50), from: null, last_page: number, last_page_url: string(len=50), links: [{url: null, label: string(len=16), active: boolean}], next_page_url: null, path: string(len=43), per_page: number, prev_page_url: null, to: null, total: number, url: string(len=43), status: number}
```
### get_services
```
{current_page: number, data: [], first_page_url: string(len=51), from: null, last_page: number, last_page_url: string(len=51), links: [{url: null, label: string(len=16), active: boolean}], next_page_url: null, path: string(len=44), per_page: number, prev_page_url: null, to: null, total: number, url: string(len=44), status: number}
```
### get_events
```
{status: number, items: {data: [], path: string(len=42), per_page: number, next_page_url: null, prev_page_url: null}}
```
### get_history
```
{items: [], device: {id: number, user_id: null, current_driver_id: null, timezone_id: null, traccar_device_id: number, icon_id: number, model_id: null, icon_colors: {moving: string(len=5), stopped: string(len=6), offline: string(len=3), engine: string(len=6), blocked: string(len=5)}, active: number, kind: number, deleted: number, name: string(len=10), imei: <hidden>, fuel_measurement_id: number, fuel_quantity: string(len=4), fuel_price: string(len=4), fuel_per_km: string(len=6), fuel_per_h: string(len=6), sim_number: string(len=0), msisdn: null, device_model: string(len=0), plate_number: <hidden>, vin: string(len=0), registration_number: string(len=0), object_owner: string(len=0), additional_notes: string(len=0), authentication: string(len=0), comment: string(len=0), expiration_date: null, sim_expiration_date: string(len=10), sim_activation_date: string(len=10), installation_date: <hidden>, tail_color: string(len=7), tail_length: number, engine_hours: string(len=3), detect_engine: string(len=3), detect_speed: string(len=3), detect_distance: null, min_moving_speed: number, min_fuel_fillings: number, min_fuel_thefts: number, snap_to_road: number, gprs_templates_only: <hidden>, valid_by_avg_speed: number, parameters: null, currents: null, created_at: string(len=19), updated_at: string(len=19), forward: null, device_type_id: null, app_tracker_login: number, fuel_detect_sec_after_stop: number, vrn: string(len=0), make: string(len=0), model: string(len=0), colour: string(len=0), engine: string(len=0), chasis_no: string(len=0), type: string(len=0), owner_name: string(len=0), corporate_name: string(len=0), bank_name: string(len=0), insurance_name: string(len=0), province: string(len=0), city: string(len=0), geofence: string(len=0), value_added_services: string(len=0), sales_person: string(len=0), installer: string(len=0), customer_name: string(len=0), mobile_1: <hidden>, mobile_2: <hidden>, secondary_mobile_no: <hidden>, emergency1_mobile_no: <hidden>, emergency2_mobile_no: <hidden>, nic_no: string(len=0), address: <hidden>, mother_name: string(len=0), date_of_birth: string(len=10), normal_password: <hidden>, emergency_password: <hidden>, instructions: string(len=0), sensors: [], traccar: {id: number, name: string(len=10), uniqueId: string(len=15), latestPosition_id: <hidden>, lastValidLatitude: <hidden>, lastValidLongitude: <hidden>, other: null, speed: null, time: null, device_time: null, server_time: null, ack_time: null, altitude: null, course: null, power: null, address: <hidden>, protocol: null, latest_positions: <hidden>, moved_at: null, stoped_at: null, move_begin_at: null, stop_begin_at: null, parked_end_at: null, engine_on_at: null, engine_off_at: null, engine_changed_at: null, updated_at: null, database_id: null}}, distance_sum: string(len=4), top_speed: string(len=5), move_duration: string(len=2), stop_duration: string(len=2), fuel_consumption: null, sensors: [{id: string(len=5), name: string(len=5), sufix: string(len=3)}], fuel_consumption_arr: [], item_class: [{id: number, value: string(len=5), title: string(len=5)}], images: [{id: number, value: string(len=57), title: string(len=57)}], status: number}
```
### send_command_data / send_gprs_command
```
(নেই)
```
### POST generate_report
```
(নেই)
```
### geocoder (address)
```
(নেই)
```
