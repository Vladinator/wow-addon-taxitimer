---@meta

---@type MessageFrame
DEFAULT_CHAT_FRAME = nil

---@type table<string, fun(message: string?)>
SlashCmdList = {}

---@type Frame
StopwatchFrame = nil

---`timer` is the seconds it shows.
---@type Frame|{ timer: number? }
StopwatchTicker = nil

function Stopwatch_Toggle() end
function Stopwatch_Clear() end
function Stopwatch_Play() end
---@return boolean
function Stopwatch_IsPlaying() end
---@param hours number
---@param minutes number
---@param seconds number
function Stopwatch_StartCountdown(hours, minutes, seconds) end

---@class FlightMapFlightPointPinMixin
---@field OnMouseEnter fun(self: FlightMapFlightPointPinMixin)
FlightMap_FlightPointPinMixin = {}

---What the gossip scroll box holds for a button; `info` is for `GOSSIP_BUTTON_TYPE_OPTION`.
---@class GossipElementData
---@field buttonType number
---@field info GossipOptionUIInfo

---The scroll box that made the button can tell what it shows.
---@class GossipTitleButton : Button
---@field GetElementData? fun(self: GossipTitleButton): GossipElementData?

---@type number
GOSSIP_BUTTON_TYPE_OPTION = 3

---@class GossipTitleButtonMixin
---@field OnEnter fun(self: GossipTitleButton)
---@field OnLeave fun(self: GossipTitleButton)
GossipTitleButtonMixin = {}

--
-- MARK: Blizzard_Settings
--

---@class SettingsCategory

---@class SettingsSetting
---@field SetValueChangedCallback fun(self: SettingsSetting, callback: fun(setting: SettingsSetting, value: any))

---@class SettingsInitializer
---The control is only available while its parent is and the predicate says so.
---@field SetParentInitializer fun(self: SettingsInitializer, parent: SettingsInitializer, modifyPredicate?: fun(): boolean)

---@class SettingsControlTextContainer
---@field Add fun(self: SettingsControlTextContainer, value: any, label: string, tooltip?: string)
---@field GetData fun(self: SettingsControlTextContainer): table[]

---@class SettingsVarType
---@field Boolean "boolean"
---@field String "string"
---@field Number "number"

---@class SettingsPolyfill
---@field VarType SettingsVarType
---@field RegisterVerticalLayoutCategory fun(name: string): SettingsCategory, table
---The setting is kept in `variableTbl[variableKey]`.
---@field RegisterAddOnSetting fun(category: SettingsCategory, variable: string, variableKey: string, variableTbl: table, variableType: string, name: string, defaultValue: any): SettingsSetting
---@field CreateDropdown fun(category: SettingsCategory, setting: SettingsSetting, options: (fun(): table[])|table[], tooltip?: string): SettingsInitializer
---@field CreateCheckbox fun(category: SettingsCategory, setting: SettingsSetting, tooltip?: string): SettingsInitializer
---@field CreateControlTextContainer fun(): SettingsControlTextContainer
---Call once the category is complete.
---@field RegisterAddOnCategory fun(category: SettingsCategory)
---@field RegisterInitializer fun(category: SettingsCategory, initializer: SettingsInitializer)
Settings = {}

--
-- MARK: LibEditMode
--

-- `layoutName` is the active Edit Mode layout.
---@alias LibEditModePositionCallback fun(frame: Frame, layoutName: string, point: FramePoint, x: number, y: number)

-- Where a frame is until it is moved.
---@class LibEditModeDefaultPosition
---@field point FramePoint
---@field x number
---@field y number

---@alias LibEditModeEvent "enter"|"exit"|"layout"|"create"|"rename"|"delete"

-- A setting in the dialog of a frame.
---@class LibEditModeSetting
---@field kind number One of `SettingType`.
---@field name string The label.
---@field desc? string Shown in a tooltip.
---@field default any
---@field get fun(layoutName: string): any
---@field set fun(layoutName: string, value: any, fromReset: boolean)
---@field disabled? boolean|fun(): boolean
---@field hidden? boolean|fun(): boolean

-- A show/hide toggle.
---@class LibEditModeCheckbox : LibEditModeSetting
---@field default boolean
---@field get fun(layoutName: string): boolean
---@field set fun(layoutName: string, value: boolean, fromReset: boolean)

---@class LibEditModeSlider : LibEditModeSetting
---@field default number
---@field get fun(layoutName: string): number
---@field set fun(layoutName: string, value: number, fromReset: boolean)
---@field minValue? number Default 0.
---@field maxValue? number Default 1.
---@field valueStep? number Default 1.
---@field formatter? fun(value: number): number

---@class LibEditModeDropdownOption
---@field text string
---@field value? any The text if it is not set.

---@class LibEditModeDropdown : LibEditModeSetting
---@field values? LibEditModeDropdownOption[]|fun(): LibEditModeDropdownOption[]
---@field multiple? boolean
---@field generator? fun(dropdown: Frame, rootDescription: table, setting: LibEditModeDropdown)
---@field height? number

---@class LibEditModeColorPicker : LibEditModeSetting
---@field default ColorMixin
---@field get fun(layoutName: string): ColorMixin
---@field set fun(layoutName: string, value: ColorMixin, fromReset: boolean)
---@field hasOpacity? boolean

---@class LibEditModeDivider : LibEditModeSetting
---@field hideLabel? boolean

---@class LibEditModeExpander : LibEditModeSetting
---@field hideArrow? boolean
---@field expandedLabel? string Both labels are needed for them to be used.
---@field collapsedLabel? string

---@alias LibEditModeSettingObject LibEditModeCheckbox|LibEditModeSlider|LibEditModeDropdown|LibEditModeColorPicker|LibEditModeDivider|LibEditModeExpander

-- A button in the dialog of a frame.
---@class LibEditModeButton
---@field text string
---@field click fun()

---@class LibEditModeSettingType
---@field Dropdown number
---@field Checkbox number
---@field Slider number
---@field ColorPicker number
---@field Divider number
---@field Expander number

-- The `LibEditMode` methods in use. Without Edit Mode the stand-in does nothing and `IsInEditMode` is false.
---@class LibEditModePolyfill
---@field SettingType LibEditModeSettingType
---`callback` on every move, `default` position until then, `name` defaults to the frame's.
---@field AddFrame fun(self: LibEditModePolyfill, frame: Frame, callback: LibEditModePositionCallback, default: LibEditModeDefaultPosition, name?: string)
---@field AddFrameSettings fun(self: LibEditModePolyfill, frame: Frame, settings: LibEditModeSettingObject[])
---@field AddFrameSettingsButtons fun(self: LibEditModePolyfill, frame: Frame, buttons: LibEditModeButton[])
---The setting stays shown.
---@field EnableFrameSetting fun(self: LibEditModePolyfill, frame: Frame, settingName: string)
---@field DisableFrameSetting fun(self: LibEditModePolyfill, frame: Frame, settingName: string)
---Redraws the dialog after a setting changed elsewhere.
---@field RefreshFrameSettings fun(self: LibEditModePolyfill, frame: Frame)
---`layout` also fires at login, with the name and index of the layout.
---@field RegisterCallback fun(self: LibEditModePolyfill, event: LibEditModeEvent, callback: fun(...))
---@field IsInEditMode fun(self: LibEditModePolyfill): boolean
---Nil until the server has given it (use the `layout` callback).
---@field GetActiveLayout fun(self: LibEditModePolyfill): number?
---@field GetActiveLayoutName fun(self: LibEditModePolyfill): string?
---As given to `AddFrame`.
---@field GetFrameDefaultPosition fun(self: LibEditModePolyfill, frame: Frame): LibEditModeDefaultPosition?

--
-- MARK: Dialogs and the settings buttons
--

---@class StaticPopupDialog
---@field text string
---@field button1? string
---@field button2? string
---@field OnAccept? fun()
---@field timeout? number
---@field whileDead? boolean
---@field hideOnEscape? boolean

---@type table<string, StaticPopupDialog>
StaticPopupDialogs = {}

---@param which string
---@param textArg1? any
---@param textArg2? any
---@param data? any
function StaticPopup_Show(which, textArg1, textArg2, data) end

---@type string
YES = nil

---@type string
NO = nil

---A row of the settings with a button.
---@param name string
---@param buttonText string|fun(): string
---@param buttonClick fun(button: Button)
---@param tooltip? string
---@param addSearchTags boolean
---@return SettingsInitializer
function CreateSettingsButtonInitializer(name, buttonText, buttonClick, tooltip, addSearchTags) end

