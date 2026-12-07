--!strict
-- Petit Signal typé pour la communication entre systèmes (pas de _G).
-- Exemple : PlayerData.ProfileLoaded:Connect(function(player, profile) ... end)

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

local Signal = {}

function Signal.new<T...>(): Signal<T...>
	local handlers: { [Connection]: (T...) -> () } = {}

	local function connect(handler: (T...) -> ()): Connection
		local connection: Connection
		connection = {
			Connected = true,
			Disconnect = function(_self: Connection)
				connection.Connected = false
				handlers[connection] = nil
			end,
		}
		handlers[connection] = handler
		return connection
	end

	local signal: Signal<T...> = {
		Connect = function(_self: Signal<T...>, handler: (T...) -> ()): Connection
			return connect(handler)
		end,
		Once = function(_self: Signal<T...>, handler: (T...) -> ()): Connection
			local connection: Connection
			connection = connect(function(...: T...)
				connection:Disconnect()
				handler(...)
			end)
			return connection
		end,
		Fire = function(_self: Signal<T...>, ...: T...)
			-- copie : un handler peut se déconnecter pendant l'envoi
			local snapshot: { (T...) -> () } = {}
			for _, handler in handlers do
				table.insert(snapshot, handler)
			end
			for _, handler in snapshot do
				task.spawn(handler, ...)
			end
		end,
		DisconnectAll = function(_self: Signal<T...>)
			for connection in handlers do
				connection.Connected = false
			end
			table.clear(handlers)
		end,
	}
	return signal
end

return Signal
