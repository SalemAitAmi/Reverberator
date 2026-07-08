classdef a < audioPlugin    
    properties
        decayGain = 0.85           % Specifies how fast reflections die down
        diffusetotalDelayMs = 1000 % Specifies the total length of the diffuse steps in ms
        fdnDelayMs = 150           % Specifies the delay for the FDN
        numChannelsEnum = '4'      % Specifies the amount of channels for the diffuse step (must be a power of 2 (or multiple of 4) for hadamard matrix mixing) 
        diffuseSteps = 4           % Specifies how many times to run the diffuse step
    end
    properties (Access = private)
        % Use this section to initialize properties that the end-user does
        % not interact with directly.
        Fs
        numChannelsInt
        delaysHz
        flipPolarity
        diffuserDelayLine
        fdnDelayLine
    end
    properties (Constant)
        PluginInterface = audioPluginInterface( ...
            audioPluginParameter('decayGain','DisplayName', 'Decay Gain', 'Mapping', {'lin', 0, 0.99}), ...
            audioPluginParameter('diffusetotalDelayMs','DisplayName','Total Diffuse Delay (ms)', 'Mapping', {'lin', 0, 2000}),...
            audioPluginParameter('fdnDelayMs','DisplayName','FDN Delay', 'Mapping', {'lin', 0, 250}),...
            audioPluginParameter('diffuseSteps', 'DisplayName', 'Diffuse Steps', 'Mapping',{'int', 1, 12}),...
            audioPluginParameter('numChannelsEnum', 'DisplayName', 'Number of Channels', 'Mapping',{'enum', '4', '8', '16'}));
    end
    methods
        function plugin = a()
            % Sample frquency 
            plugin.Fs = getSampleRate(plugin);
            plugin.initDelayLines();
            % Diffuser delay line
            plugin.diffuserDelayLine = audioexample.DelayFilter('SampleRate', fs);
            % Feedback Delay Network delay line
            plugin.fdnDelayLine = audioexample.DelayFilter('FeedbackLevel', plugin.decayGain, 'SampleRate', fs);
        end
        function out = process(plugin, in)
            % This reverberator processes the input by duplicating it into
            % multiple channels that are each delayed by a different amount
            fs = plugin.Fs;
            totalDelayHz = plugin.diffusetotalDelayMs*0.001*fs;  % Compute the total delay in samples
            len = size(in, 1);
            % Cast string array parameter to integer
            if strcmp(plugin.numChannelsEnum, '4')
                plugin.numChannelsInt = 4;
            elseif strcmp(plugin.numChannelsEnum, '8')
                plugin.numChannelsInt = 8;
            elseif strcmp(plugin.numChannelsEnum, "16")
                plugin.numChannelsInt = 16;
            else
                out = in;
                return
            end
            

            % Allocate memory based on the number of channels used
            if plugin.numChannelsInt == 4
                % Duplicate input alternatively into 4 channels 
                inMultiChannel = [in(:,1), in(:,2), in(:,1), in(:,2)];
                % Set up delay lines
                delayedInput = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
                % Allocate memory for result of hadamard mixing 
                mixed = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
                % Allocate memory for story result of each diffusion step
                % as input to the next
                diffused = inMultiChannel;
                % Wet signal
                wet = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
            elseif plugin.numChannelsInt == 8
                % 8 channels
                inMultiChannel = [in(:,1), in(:,2), in(:,1), in(:,2),...
                                  in(:,1), in(:,2), in(:,1), in(:,2)];
                delayedInput = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                                zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
                mixed = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                         zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
                diffused = inMultiChannel;
                wet = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                       zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
            elseif plugin.numChannelsInt == 16
                % 16 channels
                inMultiChannel = [in(:,1), in(:,2), in(:,1), in(:,2),...
                                  in(:,1), in(:,2), in(:,1), in(:,2),...
                                  in(:,1), in(:,2), in(:,1), in(:,2),...
                                  in(:,1), in(:,2), in(:,1), in(:,2)];
                delayedInput = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                                zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                                zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                                zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
                mixed = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                         zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                         zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                         zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
                diffused = inMultiChannel;
                wet = [zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                       zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                       zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1),...
                       zeros(len, 1), zeros(len, 1), zeros(len, 1), zeros(len, 1)];
            else
                out = in;
                return
            end

            % Diffusion step: 
            % - Split the signal into 2^n channels
            % - Delay each channel by a different amount
            % - Change polarity if value is set for a channel
            % - Shuffle
            % - For final diffusion step, feed output into FDN
            % - Otherwise, feed output to next diffusion step

            % Set delay for each line
            plugin.setDelays(totalDelayHz, 'doubling');
            % Set polarity randomly for each channel
            plugin.setPolarity();

            for step=1:plugin.diffuseSteps
                % If this is the first diffuse step, then diffuse the multi
                % channel input. Otherwise, diffuse the outpout of the
                % previous step.
                for c=1:plugin.numChannelsInt
                    delayedInput(:,c) = plugin.diffuserDelayLine(plugin.delaysHz(c), diffused(:,c));
                end
             
     
                % Flip polarity
                for c=1:plugin.numChannelsInt
                    if plugin.flipPolarity(c)
                        delayedInput(:,c) = -1*delayedInput(:,c);
                    end
                end

                % Shuffle columns (Channels)
                delayedInput = delayedInput(:,randperm(plugin.numChannelsInt));

                % Use a hadamard matrix to mix the echoes together in every
                % channel (Behaves like a multi dimensional allpass)
                H = hadamard(plugin.numChannelsInt);
                %sum(delayedInput(1,:).^[2 2 2 2]) % Energy before
                if plugin.numChannelsInt == 4
                    for c=1:plugin.numChannelsInt
                        mixed(:, c) = H(c, 1)*delayedInput(:,1) + H(c, 2)*delayedInput(:,2) + H(c, 3)*delayedInput(:,3) + H(c, 4)*delayedInput(:,4);
                    end
                elseif plugin.numChannelsInt == 8
                    for c=1:plugin.numChannelsInt
                        mixed(:, c) = H(c, 1)*delayedInput(:,1) + H(c, 2)*delayedInput(:,2) + H(c, 3)*delayedInput(:,3) + H(c, 4)*delayedInput(:,4)+...
                                      H(c, 5)*delayedInput(:,5) + H(c, 6)*delayedInput(:,6) + H(c, 7)*delayedInput(:,7) + H(c, 8)*delayedInput(:,8);
                    end
                elseif plugin.numChannelsInt == 16
                    for c=1:plugin.numChannelsInt
                        mixed(:, c) = H(c, 1)*delayedInput(:,1) + H(c, 2)*delayedInput(:,2) + H(c, 3)*delayedInput(:,3) + H(c, 4)*delayedInput(:,4)+...
                                      H(c, 5)*delayedInput(:,5) + H(c, 6)*delayedInput(:,6) + H(c, 7)*delayedInput(:,7) + H(c, 8)*delayedInput(:,8)+...
                                      H(c, 9)*delayedInput(:,9) + H(c, 10)*delayedInput(:,10) + H(c, 11)*delayedInput(:,11) + H(c, 12)*delayedInput(:,12)+...
                                      H(c, 13)*delayedInput(:,13) + H(c, 14)*delayedInput(:,14) + H(c, 15)*delayedInput(:,15) + H(c, 16)*delayedInput(:,16);
                    end
                end
                % Scale the result approprietly
                scaleFactor = sqrt(1/plugin.numChannelsInt);
                mixed = scaleFactor*mixed;
                %sum(mixed(1,:).^[2 2 2 2]) % Energy after = Energy before
                diffused = mixed;
            end
            % Feedback Delay Network (FDN)
            fdnDelayHz = plugin.fdnDelayMs*0.001*fs;
            for c=1:plugin.numChannelsInt
                wet(:,c) = plugin.fdnDelayLine(fdnDelayHz, diffused(:,c));
            end
            %sum(wet(1,:).^[2 2 2 2]) % Energy before
            wet = plugin.householder(wet);
            %sum(wet(1,:).^[2 2 2 2]) % Energy after = Energy before
            final = in + plugin.makeStereo(wet);
            stereo = final;
            % Normalize
            stereo = stereo*max(abs(stereo(:)));
            out = stereo;
            %out = in;
        end
        function setDelays(plugin, totalDelayHz, mode)
            % Randomly set the delay for each channel within the range of
            % the total delay
            plugin.delaysHz = zeros(1, plugin.numChannelsInt); % Allocate memory
            if strcmp(mode,'randomInRange')
                for c=1:plugin.numChannelsInt
                    low = totalDelayHz*c/plugin.numChannelsInt;
                    high = totalDelayHz*(c+1)/plugin.numChannelsInt;
                    plugin.delaysHz(c) = low + (high-low)*rand(1,1);  % Randomly generate a delay within the range [low, high]
                end
            elseif strcmp(mode, 'doubling')
                d = totalDelayHz/2;
                for c=1:plugin.numChannelsInt
                    plugin.delaysHz(plugin.numChannelsInt - (c-1)) = d;
                    d = d/2;
                end
            end

        end
        function setPolarity(plugin)
            plugin.flipPolarity = zeros(1, plugin.numChannelsInt);
            for c=1:plugin.numChannelsInt
                plugin.flipPolarity(c) = mod(randi(100),2);
            end
        end
        function mixed = householder(plugin, input)
            if plugin.numChannelsInt == 4
                tmp = input(:,1) + input(:,2) + input(:,3) + input(:,4);
                tmp = tmp * (-2/plugin.numChannelsInt);
                mixed = input + tmp;
            elseif plugin.numChannelsInt == 8
                tmp = input(:,1) + input(:,2) + input(:,3) + input(:,4)+...
                      input(:,5) + input(:,6) + input(:,7) + input(:,8);
                tmp = tmp * (-2/plugin.numChannelsInt);
                mixed = input + tmp;
            elseif plugin.numChannelsInt == 16
                tmp = input(:,1) + input(:,2) + input(:,3) + input(:,4)+...
                      input(:,5) + input(:,6) + input(:,7) + input(:,8)+...
                      input(:,9) + input(:,10) + input(:,11) + input(:,12)+...
                      input(:,13) + input(:,14) + input(:,15) + input(:,16);
                tmp = tmp * (-2/plugin.numChannelsInt);
                mixed = input + tmp;
            else
                mixed = input;
            end
        end
        function samples = makeStereo(plugin, final)
            if plugin.numChannelsInt == 4
                newSamples = [final(:,1)+final(:,2)+final(:,3)+final(:,4),final(:,1)+final(:,2)+final(:,3)+final(:,4)];
                samples = newSamples/plugin.numChannelsInt;
            elseif plugin.numChannelsInt == 8
                newSamples = [final(:,1)+final(:,3)+final(:,5)+final(:,7)+final(:,2)+final(:,4)+final(:,6)+final(:,8),...
                              final(:,1)+final(:,3)+final(:,5)+final(:,7)+final(:,2)+final(:,4)+final(:,6)+final(:,8)];
                samples = newSamples/plugin.numChannelsInt;
            elseif plugin.numChannelsInt == 16
                newSamples = [final(:,1)+final(:,3)+final(:,5)+final(:,7)+final(:,9)+final(:,11)+final(:,13)+final(:,15),...
                              final(:,2)+final(:,4)+final(:,6)+final(:,8)+final(:,10)+final(:,12)+final(:,14)+final(:,16)];
                samples = newSamples/plugin.numChannelsInt;
            else 
                samples = final;
            end
        
        end
        function reset(plugin)
            fs = getSampleRate(plugin);
            plugin.Fs = fs;
            % Reset diffuse delay
            plugin.diffuserDelayLine.SampleRate = fs;
            reset(plugin.diffuserDelayLine);
            % Reset FDN delay
            plugin.fdnDelayLine.SampleRate = fs;
            reset(plugin.fdnDelayLine)
        end
    end
    methods (Static)
           function delays = calculateDelays(totalDelayHz, numChannels, mode)
               if strcmp(mode, 'doubling')
                   delays = totalDelayHz / 2 .* (1 / (2 .^ (0:numChannels - 1)));
               else
                   error('Invalid delay mode.');
               end
           end
    end
end