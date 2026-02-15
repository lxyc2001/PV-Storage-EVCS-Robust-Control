
% load('EV_55days.mat'); % 1440×55矩阵 (每分钟数据)

load('EV_72days.mat'); % 1440×55矩阵 (每分钟数据)

% 初始化15分钟间隔矩阵
% ev_15min = zeros(55, 96); % 55天×96个15分钟间隔

ev_15min = zeros(72, 96); % 55天×96个15分钟间隔

% 处理EV数据 - 转换为15分钟平均值
% for day = 1:55

for day = 1:72
    % 将分钟数据转换为15分钟区块
    minute_data = EV_72days(:, day);
    reshaped_data = reshape(minute_data, 15, 96); % 15分钟×96区块
    ev_15min(day, :) = 80 * abs(mean(reshaped_data, 1)); % EV充电负荷
end

% Load data (ensure 'ev_15min' is in workspace)
% ev_15min = ...; % 55x96 matrix of charging loads (kWh)

% Compute load differences (new arrivals per interval)
[n_days, n_intervals] = size(ev_15min);
arrivals = zeros(n_days, n_intervals);
for day = 1:n_days
    load_day = ev_15min(day, :);
    % Prepend '0' to compute difference from start of day
    d = diff([0, load_day]); 
    arrivals(day, :) = max(0, d); % Ignore decreases (departures)
end

% Sum arrivals across all days
total_arrivals = sum(arrivals, 1); % 1x96 vector

% Compute probability distribution
total_all_arrivals = sum(total_arrivals(:));
prob_dist = total_arrivals / total_all_arrivals; % Probability per interval

% Generate time labels (start of each 15-min interval)
time_str = strings(1, n_intervals);
for t = 0:n_intervals-1
    hours = floor(t * 0.25);
    minutes = rem(t * 15, 60);
    time_str(t+1) = sprintf('%02d:%02d', hours, minutes);
end

% Plot probability distribution
bar(prob_dist, 'BarWidth', 1);
xticks(1:4:96); % Show every 4th interval (hourly)
xticklabels(time_str(1:4:96));
xlabel('Time of Day');
ylabel('Probability');
title('EV Arrival Time Probability Distribution');
grid on;



% Parameters (customize based on your data)
prob_arrival = prob_dist;          % 96-element arrival probability vector
total_days = 72;              % Simulate 55 days
mean_arrivals_per_day = 100;  % Average EVs/day
mean_energy = 40;             % Mean session energy (kWh)
std_energy = 10;              % Session energy std dev
mean_power = 7;               % Mean charging power (kW)
std_power = 1;                % Charging power std dev

% Generate load matrix
ev_load = generateEVLoad(prob_arrival, total_days, mean_arrivals_per_day, ...
                         mean_energy, std_energy, mean_power, std_power);

% Visualize daily average profile
avg_daily_load = mean(ev_load, 1);
time = (0:95)/4; % Hours (00:00 to 23:45)

figure
plot(time, avg_daily_load, 'LineWidth', 1.5);
xlabel('Time of Day (Hours)');
ylabel('Average Load (kWh)');
title('Average Daily Charging Profile');
grid on;